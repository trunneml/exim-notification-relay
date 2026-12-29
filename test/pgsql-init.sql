-- Clients of the mail test for CLIENTS_SOURCE=pgsql: the rows of test/clients
-- and the client "removed", which run.sh deletes during its connection.
CREATE TABLE clients (
  username      text PRIMARY KEY,
  password_hash text NOT NULL,
  destination   text
);
INSERT INTO clients VALUES
  ('test',    '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'dest@example.test'),
  ('nodest',  '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', NULL),
  ('unqual',  '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'admin'),
  ('multi',   '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'a@example.test, b@example.test'),
  ('removed', '$2b$05$APZxyDOfmPnknljc2A.YPein67hRxD29P0NH7.jhI1v7K/whXylqe', 'removed@example.test');
CREATE VIEW relay_clients AS SELECT username, password_hash, destination FROM clients;
CREATE ROLE relay LOGIN PASSWORD 'p@ss/w:rd';
GRANT SELECT ON relay_clients TO relay;
