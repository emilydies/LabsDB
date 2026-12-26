CREATE EXTENSION btree_gist;
CREATE TABLE car(
 id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 plate text UNIQUE NOT NULL, model text NOT NULL,
 rate int NOT NULL CHECK(rate BETWEEN 1 AND 100000));
CREATE TABLE customer(
 id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 name text NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 60),
 phone text UNIQUE NOT NULL CHECK(phone ~ '^[0-9]{11}$'));
CREATE TABLE rental(
 id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 car_id int NOT NULL REFERENCES car, customer_id int NOT NULL REFERENCES customer,
 start_on date NOT NULL, end_on date NOT NULL,
 CHECK(end_on-start_on BETWEEN 1 AND 30),
 price int NOT NULL CHECK(price BETWEEN 1 AND 100000),
 amount int GENERATED ALWAYS AS ((end_on-start_on)*price) STORED,
 state text NOT NULL DEFAULT 'Бронь' CHECK(state IN ('Бронь','Выдан','Закрыт','Отмена')),
 EXCLUDE USING gist(car_id WITH =, daterange(start_on,end_on,'[)') WITH &&)
 WHERE (state IN ('Бронь','Выдан')));
CREATE UNIQUE INDEX one_out ON rental(car_id) WHERE state='Выдан';
CREATE INDEX client_history ON rental(customer_id,start_on);
CREATE TABLE event_log(
 id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 rental_id int NOT NULL REFERENCES rental, state text NOT NULL,
 at_time timestamptz NOT NULL DEFAULT now());
