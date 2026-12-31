from alembic import op

revision = "dc002"
down_revision = "dc001"


def upgrade():
    op.execute("""
    CREATE TABLE audit_log(
        id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        created_at timestamptz DEFAULT now(),
        space uuid, account uuid, session_id uuid, method text, endpoint text);
    CREATE INDEX by_account ON audit_log(account,created_at);
    CREATE INDEX display_owner ON displays(owner);
    CREATE INDEX session_account ON sessions(account);
    """)
