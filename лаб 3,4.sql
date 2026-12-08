 ЛАБ 3

-- таблица для логов
CREATE TABLE IF NOT EXISTS action_log (
    log_id INT PRIMARY KEY AUTO_INCREMENT,
    action_message VARCHAR(255),
    action_date DATETIME
);

-- таблица которая считает проживания
CREATE TABLE IF NOT EXISTS room_stay_counter (
    room_id INT PRIMARY KEY,
    stays_count INT NOT NULL DEFAULT 0
);

-- таблица для бэкапа гостей
CREATE TABLE IF NOT EXISTS guest_backup (
    guest_id INT,
    full_name VARCHAR(150),
    phone VARCHAR(50),
    citizenship VARCHAR(60),
    backup_date DATETIME
);

-- процедура: статистика по тарифам
DELIMITER //
CREATE PROCEDURE GetTariffStats()
BEGIN
    SELECT
        SUM(price_per_night) AS total_sum,
        AVG(price_per_night) AS average_price,
        MAX(price_per_night) AS max_price,
        MIN(price_per_night) AS min_price
    FROM tariff;
END //
DELIMITER ;

-- процедура: записать в лог
DELIMITER //
CREATE PROCEDURE AddLogEntry()
BEGIN
    INSERT INTO action_log (action_message, action_date)
    VALUES ('Выполнен расчет статистики по тарифам', NOW());
END //
DELIMITER ;

-- функция: сколько гостей из страны
DELIMITER //
CREATE FUNCTION CountGuestsFromCountry(country_name VARCHAR(60))
RETURNS INT -- тк мы не можем людей делить поэтому возвращает целое
READS SQL DATA
RETURN (
    SELECT COUNT(*) FROM guest WHERE citizenship = country_name
) //
DELIMITER ;

-- функция: сколько номеров на этаже
DELIMITER //
CREATE FUNCTION CountRoomsOnFloor(floor_num INT)
RETURNS INT
READS SQL DATA
RETURN (
    SELECT COUNT(*) FROM room WHERE floor = floor_num
) //
DELIMITER ;

-- триггер: когда добавили проживание счётчик +1
DELIMITER //
CREATE TRIGGER trg_stay_insert
AFTER INSERT ON stay 
FOR EACH ROW
BEGIN
    INSERT INTO room_stay_counter (room_id, stays_count)
    VALUES (NEW.room_id, 1)
    ON DUPLICATE KEY UPDATE stays_count = stays_count + 1;  -- вставить строчку с добавлением а если строчка есть то просто обновить ее 
END //
DELIMITER ;

-- триггер: когда удалили проживание, счётчик -1
DELIMITER //
CREATE TRIGGER trg_stay_delete
AFTER DELETE ON stay
FOR EACH ROW
BEGIN
    UPDATE room_stay_counter
    WHERE room_id = OLD.room_id;
END //
DELIMITER ;

-- процедура: резервная копия гостей 
DELIMITER //
CREATE PROCEDURE BackupGuests()
BEGIN
    DECLARE v_id INT; -- объявнене переменной
    DECLARE v_name VARCHAR(150);
    DECLARE v_phone VARCHAR(50);
    DECLARE v_cit VARCHAR(60);

    DECLARE cur CURSOR FOR
        SELECT guest_id, full_name, phone, citizenship FROM guest;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = 1;

    OPEN cur;

    read_loop: LOOP -- цикл повторения одного и того же 
        FETCH cur INTO v_id, v_name, v_phone, v_cit; --  берёт одну следующую строку из курсора и раскладывает ее по значениям переемнных 
        IF done = 1 THEN -- если строк нет то больше не читает 
            LEAVE read_loop;
        END IF;
        INSERT INTO guest_backup (guest_id, full_name, phone, citizenship, backup_date)
        VALUES (v_id, v_name, v_phone, v_cit, NOW());
    END LOOP;

    CLOSE cur;
END //
DELIMITER ;

CALL GetTariffStats();
CALL AddLogEntry();
SELECT * FROM action_log;

SELECT
    CountGuestsFromCountry('Россия')    AS guests_from_russia,
    CountGuestsFromCountry('Казахстан') AS guests_from_kazakhstan,
    CountRoomsOnFloor(1)                AS rooms_on_1st_floor,
    CountRoomsOnFloor(5)                AS rooms_on_5th_floor;

CALL BackupGuests();
SELECT * FROM guest_backup;

SELECT * FROM room_stay_counter;

ЛАБ 4

 -- создаем табличку под датасет с ошибками 
DROP TABLE IF EXISTS sales_analytics;
CREATE TABLE sales_analytics (
    sale_id INT,
    guest_name VARCHAR(150),
    service_name VARCHAR(100),
    price VARCHAR(50),
    phone VARCHAR(50),
    check_in_date VARCHAR(50),
    status VARCHAR(50)
);

LOAD DATA INFILE 'C:/испорченный датасет.csv'
INTO TABLE sales_analytics
FIELDS TERMINATED BY ';'
LINES TERMINATED BY '\n'
IGNORE 1 LINES;

-- пропуски ищем
SELECT sale_id, guest_name, price, phone
FROM sales_analytics
WHERE price IS NULL OR phone IS NULL;
SELECT
    sale_id,
    COALESCE(price, 'Цена не указана') AS price_status, -- возвращает первое ненулевое значение из списка
    COALESCE(phone, 'Телефон не указан') AS phone_status
FROM sales_analytics
WHERE price IS NULL OR phone IS NULL;

-- повторы
SELECT sale_id, guest_name, service_name, COUNT(*) AS cnt
FROM sales_analytics
GROUP BY sale_id, guest_name, service_name
HAVING COUNT(*) > 1; -- оставляет только те группы в которых больше одной строки не показывваает дуюликаты

-- приведенрие разного написания статуса к одному виду
UPDATE sales_analytics
SET status = 'Оплачено'
WHERE LOWER(TRIM(status)) = 'оплачено';

-- теелфон
UPDATE sales_analytics
SET phone = REPLACE(REPLACE(REPLACE(REPLACE(phone, ' ', ''), '-', ''), '(', ''), ')', '') --символы убивает чтоюы был просто номер без всяких 
WHERE phone IS NOT NULL;

-- переведение строки в даты
SELECT sale_id, check_in_date,
       STR_TO_DATE(check_in_date, '%d.%m.%Y') AS check_in_date_parsed
FROM sales_analytics
WHERE check_in_date IS NOT NULL;

-- перевеление строки в число
SELECT sale_id, guest_name, price
FROM sales_analytics
WHERE CONVERT(price, DECIMAL(10,2)) > 50000;

-- подсчет статистик
SELECT
    AVG(CONVERT(price, DECIMAL(10,2)))         AS avg_price,
    STDDEV_SAMP(CONVERT(price, DECIMAL(10,2))) AS std_dev,
    MIN(CONVERT(price, DECIMAL(10,2)))         AS min_price,
    MAX(CONVERT(price, DECIMAL(10,2)))         AS max_price
FROM sales_analytics
WHERE price IS NOT NULL;

-- мода
SELECT CONVERT(price, DECIMAL(10,2)) AS mode_price
FROM sales_analytics
WHERE price IS NOT NULL
GROUP BY CONVERT(price, DECIMAL(10,2))
ORDER BY COUNT(*) DESC
LIMIT 1;

-- медиана
WITH PriceData AS (
    SELECT CONVERT(price, DECIMAL(10,2)) AS p
    FROM sales_analytics
    WHERE price IS NOT NULL
)
SELECT AVG(p) AS median_price
FROM (
    SELECT p,
           ROW_NUMBER() OVER (ORDER BY p) AS row_num, -- нумерует строки по порядку цены
           COUNT(*) OVER () AS total_count -- сичтает общее количество строк 
    FROM PriceData
) AS sub
WHERE row_num IN (FLOOR((total_count + 1) / 2), CEIL((total_count + 1) / 2));

-- квартили границы групп
WITH ranked AS (
    SELECT CONVERT(price, DECIMAL(10,2)) AS p,
           NTILE(4) OVER (ORDER BY CONVERT(price, DECIMAL(10,2))) AS q
    FROM sales_analytics
    WHERE price IS NOT NULL
)
SELECT q AS quartile, MIN(p) AS min_in_group, MAX(p) AS max_in_group
FROM ranked
GROUP BY q
ORDER BY q;

-- выбросы - показывает пять самых дорогих номера
SELECT sale_id, guest_name, price
FROM sales_analytics
WHERE price IS NOT NULL
ORDER BY CONVERT(price, DECIMAL(10,2)) DESC -- сортирует по убыванию
LIMIT 5;

-- даем ранги по цене 
SELECT guest_name, price,
       DENSE_RANK() OVER (ORDER BY CONVERT(price, DECIMAL(10,2)) DESC) AS price_rank -- присваивает ранк по цене
FROM sales_analytics
WHERE price IS NOT NULL;

-- деление на 4 группы
SELECT sale_id, guest_name, price,
       NTILE(4) OVER (ORDER BY CONVERT(price, DECIMAL(10,2))) AS price_quartile -- делит строки на 4 примерно равные группы по порядку цены, каждой строке даёт номер группы 1–4
FROM sales_analytics
WHERE price IS NOT NULL;

-- цена предыдущей строки типо лаг берет значение предылущнй строчик
SELECT sale_id, check_in_date, price,
       LAG(CONVERT(price, DECIMAL(10,2))) OVER (ORDER BY check_in_date) AS previous_price -- тип данных чтобы хранить деньги типо переводим в строку число с копейками если есть это два знака после запяьтолй
FROM sales_analytics
WHERE price IS NOT NULL;

-- скользящее среднее по трем строкам
SELECT sale_id, check_in_date, price,
       AVG(CONVERT(price, DECIMAL(10,2))) OVER ( -- считает стреднее по окну из трех строк
           ORDER BY check_in_date
           ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
       ) AS moving_avg_3
FROM sales_analytics
WHERE price IS NOT NULL;
