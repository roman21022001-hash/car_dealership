-- =====================================================================
-- Этап 1. Создание схемы сырых данных и загрузка CSV-файла
-- =====================================================================

-- Шаг 2. Создание схемы raw_data и таблицы sales
CREATE SCHEMA IF NOT EXISTS raw_data;

CREATE TABLE raw_data.sales (
    id INTEGER PRIMARY KEY,
    auto VARCHAR,
    gasoline_consumption NUMERIC(3, 1),
    price NUMERIC(9, 2),
    date DATE,
    person_name VARCHAR,
    phone VARCHAR,
    discount SMALLINT,
    brand_origin VARCHAR
);

-- Шаг 3. Заполнение таблицы raw_data.sales данными из CSV-файла
COPY raw_data.sales
FROM '/Users/romansokolov/Documents/users/cars.csv'
WITH (
    FORMAT csv,
    HEADER true,
    DELIMITER ',',
    NULL 'null'
);


-- =====================================================================
-- Этап 2. Создание нормализованной схемы car_shop (до 3НФ)
-- =====================================================================

-- Шаг 5 и Шаг 6. Создание схемы car_shop и таблиц с комментариями к типам данных
CREATE SCHEMA IF NOT EXISTS car_shop;

-- Справочник стран происхождения брендов
CREATE TABLE car_shop.countries (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE /* VARCHAR(100) — названия стран состоят из букв и пробелов и имеют переменную длину; NOT NULL и UNIQUE исключают пустые и дублирующиеся записи */
);

-- Справочник брендов автомобилей
CREATE TABLE car_shop.brands (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE /* VARCHAR(100) — в названии бренда могут быть буквы, цифры и символы разной длины; UNIQUE предотвращает дублирование марок */,
    country_id INTEGER REFERENCES car_shop.countries(id) /* INTEGER — внешний ключ, совпадающий по типу с SERIAL; допускает NULL*/
);

-- Справочник моделей автомобилей
CREATE TABLE car_shop.models (
    id SERIAL PRIMARY KEY,
    brand_id INTEGER NOT NULL REFERENCES car_shop.brands(id) /* INTEGER — внешний ключ на таблицу брендов; NOT NULL, так как модель не может существовать без бренда */,
    name VARCHAR(100) NOT NULL /* VARCHAR(100) — названия моделей состоят из одного или нескольких слов, цифр и символов разной длины */,
    gasoline_consumption NUMERIC(3, 1) /* NUMERIC(3, 1) — расход топлива не может быть трёхзначным (максимум двузначное число до запятой и один знак после); допускает NULL для электромобилей */,
    UNIQUE (brand_id, name) /* Ограничение уникальности пары бренд + модель исключает дублирование одинаковых моделей внутри одного бренда */
);

-- Справочник цветов
CREATE TABLE car_shop.colors (
    id SERIAL PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE /* VARCHAR(50) — названия цветов состоят из одного слова переменной длины; NOT NULL и UNIQUE исключают пустые и повторяющиеся цвета */
);

-- Связующая таблица моделей и цветов (связь многие-ко-многим)
CREATE TABLE car_shop.model_colors (
    id SERIAL PRIMARY KEY,
    model_id INTEGER NOT NULL REFERENCES car_shop.models(id) /* INTEGER — внешний ключ на таблицу моделей; NOT NULL — поле обязательно для заполнения, чтобы каждая запись точно была привязана к конкретной модели */,
    color_id INTEGER NOT NULL REFERENCES car_shop.colors(id) /* INTEGER — внешний ключ на таблицу цветов; NOT NULL — поле обязательно для заполнения, чтобы каждая запись точно была привязана к конкретному цвету */,
    UNIQUE (model_id, color_id) /* Уникальность пары модель-цвет предотвращает дублирование расцветок для одной модели */
);

-- Справочник покупателей
CREATE TABLE car_shop.customers (
    id SERIAL PRIMARY KEY,
    person_name VARCHAR(150) NOT NULL /* VARCHAR(150) — ФИО покупателя с приставками и суффиксами имеет переменную длину */,
    phone VARCHAR(50) NOT NULL /* VARCHAR(50) — номер телефона содержит спецсимволы (+, -, скобки) и добавочные коды (x), поэтому выбран строковый тип */,
    UNIQUE (person_name, phone) /* Уникальность пары ФИО + телефон объединяет повторные покупки одного клиента и различает полных тёзок */
);

-- Таблица фактов продаж
CREATE TABLE car_shop.sales (
    id SERIAL PRIMARY KEY,
    model_id INTEGER NOT NULL REFERENCES car_shop.models(id) /* INTEGER — внешний ключ на проданную модель автомобиля */,
    color_id INTEGER NOT NULL REFERENCES car_shop.colors(id) /* INTEGER — внешний ключ на цвет проданного автомобиля */,
    customer_id INTEGER NOT NULL REFERENCES car_shop.customers(id) /* INTEGER — внешний ключ на покупателя */,
    sale_date DATE NOT NULL /* DATE — дата совершения покупки без времени суток */,
    price NUMERIC(9, 2) NOT NULL CHECK (price > 0) /* NUMERIC(9, 2) — цена с учётом скидки содержит сотые доли и не превышает семизначную сумму; numeric гарантирует точность расчётов без потери дробной части */,
    discount SMALLINT NOT NULL DEFAULT 0 CHECK (discount >= 0 AND discount <= 100) /* SMALLINT — целочисленный размер скидки в процентах (от 0 до 100) / число лежит от - 32 000 до 32 000 и явно не будет больше */
);


-- =====================================================================
-- Этап 3. Заполнение нормализованных таблиц данными
-- =====================================================================

-- Шаг 7. Перенос данных из raw_data.sales в таблицы схемы car_shop
INSERT INTO car_shop.countries (name)
SELECT DISTINCT brand_origin
FROM raw_data.sales
WHERE brand_origin IS NOT NULL;

INSERT INTO car_shop.brands (name, country_id)
SELECT DISTINCT 
    SPLIT_PART(s.auto, ' ', 1) AS brand_name,
    c.id
FROM raw_data.sales AS s
LEFT JOIN car_shop.countries AS c 
    ON s.brand_origin = c.name;

INSERT INTO car_shop.models (brand_id, name, gasoline_consumption)
SELECT DISTINCT 
    b.id,
    SUBSTRING(SPLIT_PART(s.auto, ', ', 1) FROM STRPOS(s.auto, ' ') + 1) AS model_name,
    s.gasoline_consumption
FROM raw_data.sales AS s
INNER JOIN car_shop.brands AS b 
    ON SPLIT_PART(s.auto, ' ', 1) = b.name;

INSERT INTO car_shop.colors (name)
SELECT DISTINCT SPLIT_PART(auto, ', ', 2)
FROM raw_data.sales;

INSERT INTO car_shop.model_colors (model_id, color_id)
SELECT DISTINCT 
    m.id,
    col.id
FROM raw_data.sales AS s
INNER JOIN car_shop.brands AS b 
    ON SPLIT_PART(s.auto, ' ', 1) = b.name
INNER JOIN car_shop.models AS m 
    ON m.brand_id = b.id 
   AND m.name = SUBSTRING(SPLIT_PART(s.auto, ', ', 1) FROM STRPOS(s.auto, ' ') + 1)
INNER JOIN car_shop.colors AS col 
    ON col.name = SPLIT_PART(s.auto, ', ', 2);

INSERT INTO car_shop.customers (person_name, phone)
SELECT DISTINCT 
    person_name,
    phone
FROM raw_data.sales;

INSERT INTO car_shop.sales (model_id, color_id, customer_id, sale_date, price, discount)
SELECT 
    m.id,
    col.id,
    cust.id,
    s.date,
    s.price,
    s.discount
FROM raw_data.sales AS s
INNER JOIN car_shop.brands AS b 
    ON SPLIT_PART(s.auto, ' ', 1) = b.name
INNER JOIN car_shop.models AS m 
    ON m.brand_id = b.id 
   AND m.name = SUBSTRING(SPLIT_PART(s.auto, ', ', 1) FROM STRPOS(s.auto, ' ') + 1)
INNER JOIN car_shop.colors AS col 
    ON col.name = SPLIT_PART(s.auto, ', ', 2)
INNER JOIN car_shop.customers AS cust 
    ON cust.person_name = s.person_name 
   AND cust.phone = s.phone;


-- =====================================================================
-- Этап 4. Аналитические запросы
-- =====================================================================

-- Задание 1. Процент моделей машин без параметра gasoline_consumption
SELECT 
    ROUND(COUNT(*) FILTER (WHERE gasoline_consumption IS NULL) * 100.0 / COUNT(*), 2) AS nulls_percentage_gasoline_consumption
FROM car_shop.models;

-- Задание 2. Название бренда и средняя цена автомобилей по годам с учётом скидки
SELECT 
    b.name AS brand_name,
    EXTRACT(YEAR FROM s.sale_date)::integer AS year,
    ROUND(AVG(s.price), 2) AS price_avg
FROM car_shop.sales AS s
INNER JOIN car_shop.models AS m ON s.model_id = m.id
INNER JOIN car_shop.brands AS b ON m.brand_id = b.id
GROUP BY b.name, year
ORDER BY brand_name ASC, year ASC;

-- Задание 3. Средняя цена всех автомобилей с разбивкой по месяцам в 2022 году с учётом скидки
SELECT 
    EXTRACT(MONTH FROM sale_date)::integer AS month,
    EXTRACT(YEAR FROM sale_date)::integer AS year,
    ROUND(AVG(price), 2) AS price_avg
FROM car_shop.sales
WHERE EXTRACT(YEAR FROM sale_date) = 2022
GROUP BY month, year
ORDER BY month ASC;

-- Задание 4. Список купленных машин у каждого пользователя через запятую
SELECT 
    c.person_name AS person,
    STRING_AGG(CONCAT(b.name, ' ', m.name), ', ') AS cars
FROM car_shop.sales AS s
INNER JOIN car_shop.customers AS c ON s.customer_id = c.id
INNER JOIN car_shop.models AS m ON s.model_id = m.id
INNER JOIN car_shop.brands AS b ON m.brand_id = b.id
GROUP BY c.id, c.person_name
ORDER BY person ASC;

-- Задание 5. Максимальная и минимальная цена продажи автомобиля по странам без учёта скидки
SELECT 
    c.name AS brand_origin,
    ROUND(MAX(s.price / (1 - s.discount / 100.0)), 2) AS price_max,
    ROUND(MIN(s.price / (1 - s.discount / 100.0)), 2) AS price_min
FROM car_shop.sales AS s
INNER JOIN car_shop.models AS m ON s.model_id = m.id
INNER JOIN car_shop.brands AS b ON m.brand_id = b.id
INNER JOIN car_shop.countries AS c ON b.country_id = c.id
GROUP BY c.name;

-- Задание 6. Количество пользователей из США (номер телефона начинается на +1)
SELECT COUNT(*) AS persons_from_usa_count
FROM car_shop.customers
WHERE phone LIKE '+1%';

