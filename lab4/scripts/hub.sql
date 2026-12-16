CREATE TABLE fleet(id int PRIMARY KEY,site text NOT NULL,model text,
 rate int NOT NULL CHECK(rate>0),base int NOT NULL);
INSERT INTO fleet VALUES
 (1,'north','Polo',2400,2400),(2,'north','Rio',3000,3000),
 (3,'south','Focus',3300,3300);
CREATE TABLE conflicts(id int,base int,central int,local_rate int,winner text);
