INSERT INTO car(plate,model,rate) VALUES
 ('А101АА','Volkswagen Polo',2400),('В202ВВ','Kia Rio',3000),('С303СС','Ford Focus',3300);
INSERT INTO customer(name,phone) VALUES ('Клиент 01','70000000001'),('Клиент 02','70000000002');

CREATE FUNCTION guard_state() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.state<>'Бронь' THEN RAISE EXCEPTION 'Начните с брони'; END IF;
 ELSIF NOT ((OLD.state='Бронь' AND NEW.state IN ('Выдан','Отмена'))
          OR (OLD.state='Выдан' AND NEW.state='Закрыт')) THEN
   RAISE EXCEPTION 'Переход запрещён';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard BEFORE INSERT OR UPDATE OF state ON rental
 FOR EACH ROW EXECUTE FUNCTION guard_state();

CREATE FUNCTION log_state() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO event_log(rental_id,state) VALUES(NEW.id,NEW.state);
 RETURN NEW;
END $$;
CREATE TRIGGER log AFTER INSERT OR UPDATE OF state ON rental
 FOR EACH ROW EXECUTE FUNCTION log_state();

CREATE PROCEDURE book(c int,u int,a date,b date) LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO rental(car_id,customer_id,start_on,end_on,price)
 VALUES(c,u,a,b,(SELECT rate FROM car WHERE id=c));
END $$;

CREATE VIEW summary AS
 SELECT c.id,c.model,count(r.id) AS trips,coalesce(sum(r.amount),0) AS revenue
 FROM car c LEFT JOIN rental r ON c.id=r.car_id AND r.state='Закрыт'
 GROUP BY c.id;
