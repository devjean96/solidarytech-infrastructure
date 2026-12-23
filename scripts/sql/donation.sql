CREATE TABLE IF NOT EXISTS public.donations (
    id SERIAL PRIMARY KEY,
    ngo_id INT NOT NULL,
    amount NUMERIC(10, 2) NOT NULL,
    donor_name VARCHAR(100) NOT NULL,
    status VARCHAR(20) NOT NULL,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

GRANT SELECT, INSERT ON TABLE public.donations TO :"app_user";
GRANT USAGE ON SEQUENCE public.donations_id_seq TO :"app_user";
