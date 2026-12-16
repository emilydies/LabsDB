\ir schema.sql
CREATE SUBSCRIPTION mirror CONNECTION :'conn'
PUBLICATION fleet WITH (create_slot=false);
