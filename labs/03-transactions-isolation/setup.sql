-- Lab 03 - shared setup. Run once before the two-session exercises.
DROP TABLE IF EXISTS accounts;
CREATE TABLE accounts (
  id      TEXT PRIMARY KEY,
  balance INT NOT NULL
);
INSERT INTO accounts VALUES ('A', 500), ('B', 500);

DROP TABLE IF EXISTS seats;
CREATE TABLE seats (
  id        INT PRIMARY KEY,
  available INT NOT NULL
);
INSERT INTO seats VALUES (1, 1);   -- exactly one seat left
