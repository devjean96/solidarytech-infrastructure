#!/usr/bin/env python3
import argparse
from base64 import b64encode
import json
import os
import secrets
import subprocess
import tempfile
from pathlib import Path
from urllib.parse import quote
from uuid import NAMESPACE_URL, uuid4, uuid5


ROOT = Path(__file__).resolve().parents[1]
SQL_DIR = ROOT / "scripts" / "sql"
ROLE_SQL = r"""
\set VERBOSITY terse
\getenv app_user APP_DB_USER
\getenv app_password APP_DB_PASSWORD
BEGIN;
SELECT pg_advisory_xact_lock(hashtext('solidarytech-bootstrap'));
SELECT format('CREATE ROLE %I LOGIN', :'app_user')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'app_user')
\gexec
ALTER ROLE :"app_user" WITH LOGIN PASSWORD :'app_password';
GRANT USAGE ON SCHEMA public TO :"app_user";
"""


def run_json(command, stdin=None):
    result = subprocess.run(
        command, input=stdin, capture_output=True, text=True, check=True
    )
    return json.loads(result.stdout)


def read_secret(aws, arn):
    result = subprocess.run(
        [*aws, "secretsmanager", "get-secret-value", "--secret-id", arn,
         "--query", "SecretString", "--output", "text"],
        capture_output=True, text=True,
    )
    if result.returncode:
        if "ResourceNotFoundException" in result.stderr:
            return None
        result.check_returncode()

    credentials = json.loads(result.stdout)
    if not all(isinstance(credentials.get(key), str) and credentials[key]
               for key in ("username", "password")):
        raise ValueError("O segredo PostgreSQL deve conter username e password.")
    return credentials


def application_credentials(aws, service, arn):
    credentials = read_secret(aws, arn)
    if credentials is not None:
        return credentials

    credentials = {
        "username": f"{service}_app",
        "password": secrets.token_urlsafe(32),
    }
    # O token estável impede duas inicializações simultâneas de gravarem senhas diferentes.
    result = subprocess.run(
        [*aws, "secretsmanager", "put-secret-value", "--secret-id", arn,
         "--client-request-token", uuid5(NAMESPACE_URL, arn).hex,
         "--secret-string", "file:///dev/stdin"],
        input=json.dumps(credentials), capture_output=True, text=True,
    )
    if result.returncode:
        credentials = read_secret(aws, arn)
        if credentials is None:
            result.check_returncode()
    return credentials


def configure_database(aws, kubectl, service, database, app_secret_arn):
    master = read_secret(aws, database["master_secret_arn"])
    if master is None:
        raise RuntimeError(f"O segredo gerenciado do RDS para {service} não está pronto.")
    app = application_credentials(aws, service, app_secret_arn)
    name = f"{service}-db-init-{uuid4().hex[:8]}"
    bootstrap_values = {
        "PGHOST": database["hostname"],
        "PGPORT": str(database["port"]),
        "PGDATABASE": database["name"],
        "PGUSER": master["username"],
        "PGPASSWORD": master["password"],
        "PGSSLMODE": "require",
        "APP_DB_USER": app["username"],
        "APP_DB_PASSWORD": app["password"],
    }

    temporary_secret = {
        "apiVersion": "v1", "kind": "Secret", "metadata": {"name": name},
        "type": "Opaque", "stringData": bootstrap_values,
    }
    pod = {
        "apiVersion": "v1",
        "kind": "Pod",
        "metadata": {"name": name},
        "spec": {
            "activeDeadlineSeconds": 300,
            "restartPolicy": "Never",
            "automountServiceAccountToken": False,
            "securityContext": {
                "runAsNonRoot": True, "runAsUser": 70, "runAsGroup": 70,
                "seccompProfile": {"type": "RuntimeDefault"},
            },
            "containers": [{
                "name": "psql",
                "image": "postgres:17-alpine",
                "command": ["sleep", "300"],
                "envFrom": [{"secretRef": {"name": name}}],
                "securityContext": {
                    "allowPrivilegeEscalation": False,
                    "capabilities": {"drop": ["ALL"]},
                },
            }],
        },
    }

    objects = {"apiVersion": "v1", "kind": "List", "items": [temporary_secret, pod]}
    try:
        kubectl("create", "-f", "-", stdin=json.dumps(objects))
        kubectl("wait", "--for=condition=Ready", f"pod/{name}", "--timeout=180s")
        sql = ROLE_SQL + (SQL_DIR / f"{service}.sql").read_text() + "\nCOMMIT;\n"
        kubectl("exec", "-i", name, "--", "psql", "-X", "-v", "ON_ERROR_STOP=1", stdin=sql)
    finally:
        kubectl("delete", f"pod/{name}", f"secret/{name}", "--ignore-not-found",
                "--wait=false", check=False)

    dsn = (
        f"postgresql://{quote(app['username'], safe='')}:{quote(app['password'], safe='')}"
        f"@{database['hostname']}:{database['port']}/{database['name']}?sslmode=require"
    )
    apply_object(kubectl, "Secret", f"{service}-service-db", {"DATABASE_URL": dsn})


def apply_object(kubectl, kind, name, values):
    # Server-side apply mantém um único gerenciador de campo e evita guardar
    # uma segunda cópia das credenciais na anotação last-applied-configuration.
    if kind == "Secret":
        values = {key: b64encode(value.encode()).decode() for key, value in values.items()}

    resource = {"apiVersion": "v1", "kind": kind, "metadata": {"name": name}, "data": values}
    kubectl("apply", "--server-side", "--field-manager=solidarytech-bootstrap",
            "-f", "-", stdin=json.dumps(resource))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sync-aws-session", action="store_true",
                        help="Atualiza o Secret Kubernetes de credenciais temporárias do AWS Academy.")
    args = parser.parse_args()
    os.environ["AWS_PAGER"] = ""

    outputs = run_json(["terraform", f"-chdir={ROOT / 'environments' / 'homolog'}", "output", "-json"])
    values = {key: output["value"] for key, output in outputs.items()}
    aws = ["aws", "--region", values["aws_region"]]
    if run_json([*aws, "sts", "get-caller-identity"])["Account"] != values["aws_account_id"]:
        raise RuntimeError("A sessão AWS ativa não pertence à conta do ambiente.")

    with tempfile.TemporaryDirectory(prefix="solidarytech-kube-") as directory:
        config = str(Path(directory) / "kubeconfig")
        subprocess.run(
            [*aws, "eks", "update-kubeconfig", "--name", values["eks_cluster_name"],
             "--kubeconfig", config],
            check=True,
        )
        namespace = values["workload_namespace"]

        def kubectl(*command, stdin=None, check=True):
            subprocess.run(
                ["kubectl", "--kubeconfig", config, "--namespace", namespace, *command],
                input=stdin, text=True, check=check,
            )

        kubectl("apply", "--server-side", "--field-manager=solidarytech-bootstrap", "-f", "-",
                stdin=json.dumps({"apiVersion": "v1", "kind": "Namespace", "metadata": {"name": namespace}}))
        apply_object(kubectl, "ConfigMap", "solidarytech-runtime", {
            "AWS_REGION": values["aws_region"],
            "AWS_DYNAMODB_TABLE": values["volunteers_table_name"],
            "AWS_SQS_URL": values["donation_events_queue_url"],
        })

        for service, database in values["postgres_databases"].items():
            configure_database(aws, kubectl, service, database, values["database_secret_arns"][service])

        if args.sync_aws_session:
            credentials = run_json([*aws, "configure", "export-credentials", "--format", "process"])
            if not credentials.get("SessionToken"):
                raise RuntimeError("A sessão ativa não contém um token temporário.")
            apply_object(kubectl, "Secret", "aws-academy-credentials", {
                "AWS_ACCESS_KEY_ID": credentials["AccessKeyId"],
                "AWS_SECRET_ACCESS_KEY": credentials["SecretAccessKey"],
                "AWS_SESSION_TOKEN": credentials["SessionToken"],
            })


if __name__ == "__main__":
    main()
