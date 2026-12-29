-- Clients of the mail test for CLIENTS_SOURCE=pgsql: the rows of test/clients
-- and the client "removed", which run.sh deletes during its connection. The
-- view has no trusted_recipients column until run.sh replaces it.
CREATE TABLE clients (
  username      text PRIMARY KEY,
  password_hash text NOT NULL,
  destination   text,
  trusted_recipients text
);
INSERT INTO clients (username, password_hash, destination) VALUES
  ('test',    '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'dest@example.test'),
  ('nodest',  '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', NULL),
  ('unqual',  '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'admin'),
  ('multi',   '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'a@example.test, b@example.test'),
  ('removed', '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'removed@example.test');
INSERT INTO clients VALUES
  ('trusted', '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'trusted-dest@example.test', 'friend@example.test,@trusted.test');
CREATE VIEW relay_clients AS SELECT username, password_hash, destination FROM clients;
CREATE ROLE relay LOGIN PASSWORD 'p@ss/w:rd';
GRANT SELECT ON relay_clients TO relay;
