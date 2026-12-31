from alembic import op

revision = "dc001"
down_revision = None


def upgrade():
    op.execute("""
    CREATE TABLE accounts(
      id uuid PRIMARY KEY, name text UNIQUE NOT NULL, hash text NOT NULL,
      created_at timestamptz DEFAULT now());
    CREATE TABLE spaces(
      id uuid PRIMARY KEY, name text NOT NULL, cursor bigint DEFAULT 0 NOT NULL);
    CREATE TABLE members(
      space uuid REFERENCES spaces, account uuid REFERENCES accounts,
      role text CHECK(role IN ('owner','admin','member','viewer')) NOT NULL,
      PRIMARY KEY(space,account));
    CREATE TABLE sessions(
      id uuid PRIMARY KEY, account uuid NOT NULL REFERENCES accounts,
      device uuid NOT NULL, access_hash text UNIQUE NOT NULL, refresh_hash text UNIQUE NOT NULL,
      expires timestamptz NOT NULL, deadline timestamptz NOT NULL);
    CREATE TABLE changes(
      space uuid REFERENCES spaces, seq bigint NOT NULL, op uuid NOT NULL,
      kind text NOT NULL, id uuid NOT NULL, revision bigint NOT NULL, device uuid NOT NULL,
      payload jsonb, created_at timestamptz DEFAULT now(), PRIMARY KEY(space,seq),
      UNIQUE(space,op), UNIQUE(space,kind,id,revision));
    CREATE TABLE matches(
      id uuid PRIMARY KEY, space uuid NOT NULL REFERENCES spaces,
      controller uuid NOT NULL REFERENCES sessions, revision bigint NOT NULL,
      state jsonb NOT NULL, updated_at timestamptz DEFAULT now());
    CREATE INDEX by_space ON matches(space,updated_at DESC);
    CREATE TABLE events(
      match uuid REFERENCES matches, seq bigint, op uuid NOT NULL, action jsonb NOT NULL,
      before_state jsonb, created_at timestamptz DEFAULT now(),
      PRIMARY KEY(match,seq), UNIQUE(match,op));
    CREATE TABLE displays(
      id uuid PRIMARY KEY, secret text UNIQUE NOT NULL, code text UNIQUE,
      match uuid REFERENCES matches, owner uuid REFERENCES sessions,
      settings jsonb DEFAULT '{}' NOT NULL, expires timestamptz NOT NULL);
    CREATE INDEX assigned ON displays(match);
    CREATE TABLE attempts(
      bucket text PRIMARY KEY, hits integer NOT NULL, expires timestamptz NOT NULL);
    """)
