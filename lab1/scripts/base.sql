CREATE TABLE route(route_id int PRIMARY KEY, route_number text UNIQUE,
 company_id int, license_id int, description text);
CREATE TABLE route_stop(route_stop_id int PRIMARY KEY, route_id int,
 stop_id int, stop_order int);
CREATE TABLE bus_stop(stop_id int PRIMARY KEY, stop_name text);
CREATE TABLE transport_company(company_id int PRIMARY KEY, company_name text);
