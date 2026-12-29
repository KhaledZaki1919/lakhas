-- Keep ciphertext in the account database so erasure and retention are atomic.
CREATE TABLE snapshots (
  owner TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  archive TEXT NOT NULL,
  parts INTEGER NOT NULL CHECK(parts BETWEEN 1 AND 16),
  created INTEGER NOT NULL,
  completed INTEGER,
  PRIMARY KEY(owner,id)
);
CREATE UNIQUE INDEX one_upload ON snapshots(owner) WHERE completed IS NULL;
CREATE TABLE chunks (
  owner TEXT NOT NULL, id TEXT NOT NULL, part INTEGER NOT NULL, data TEXT NOT NULL,
  PRIMARY KEY(owner,id,part),
  FOREIGN KEY(owner,id) REFERENCES snapshots(owner,id) ON DELETE CASCADE
);
CREATE TABLE dishes (id TEXT PRIMARY KEY, payload TEXT, revision INTEGER NOT NULL, photo INTEGER DEFAULT 0);
CREATE TABLE votes (
  owner TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  dish TEXT NOT NULL REFERENCES dishes(id) ON DELETE CASCADE,
  rating INTEGER NOT NULL CHECK(rating IN (-1,1)),
  PRIMARY KEY(owner,dish)
);
CREATE INDEX votes_by_dish ON votes(dish,rating);
CREATE TABLE submissions (
  owner TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  barcode TEXT NOT NULL, payload TEXT NOT NULL, created INTEGER NOT NULL,
  PRIMARY KEY(owner,barcode)
);
CREATE TABLE products (barcode TEXT PRIMARY KEY, payload TEXT NOT NULL);
CREATE TABLE reports (
  owner TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  barcode TEXT NOT NULL REFERENCES products(barcode) ON DELETE CASCADE,
  PRIMARY KEY(owner,barcode)
);
