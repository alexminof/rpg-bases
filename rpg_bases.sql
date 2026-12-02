-- =====================================================================
--  RPG BASES: una base de datos que se juega   (Hito 3 - Script SQL)
--  Motor: MariaDB 10.2+ / MySQL 8.0.16+ (necesitan CHECK activo)
--  Uso:   mysql -u root -p < rpg_bases.sql
--  Deja la base `rpg_bases` lista: tablas, reglas, datos, consultas y vista.
-- =====================================================================
--
--  CAMBIOS RESPECTO AL MODELO DEL HITO 2 (documentar en el informe):
--    * Clase.danio_base  (nueva): hace falta para resolver combates.
--    * Item.poder        (nueva): daño del arma / defensa de la armadura /
--                                 vida que cura la poción.
--    * Combate.id_personaje + id_monstruo son UNIQUE: un personaje pelea
--      una sola vez contra cada monstruo (si gana avanza, si pierde muere).
--
--  REGLAS IMPUESTAS EN LA BASE (dónde vive cada una):
--    R1  capacidad de carga ......... triggers trg_inventario_bi / _bu
--    R2  botín atómico .............. transacción en sp_combatir
--    R3  vida entre 0 y máxima ...... CHECK chk_pers_vida (tabla Personaje)
--    R4  avanzar de sala ............ trigger trg_personaje_bu
--    R5  un monstruo por sala ....... UNIQUE + NOT NULL en Monstruo.id_sala
--    R6  cantidad > 0 ............... CHECK en Inventario / Botin
--    R7  XP al ganar ................ sp_combatir (misma transacción)
--    R8  nivel = 1 + XP DIV 100 ..... vistas v_estado_personaje y v_stats_combate
--    R9  derrota => Muerto .......... sp_combatir
--    R10 vencer al jefe => Gano ..... sp_combatir
-- =====================================================================

DROP DATABASE IF EXISTS rpg_bases;
CREATE DATABASE rpg_bases CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE rpg_bases;

-- =====================================================================
-- 1. DDL
-- =====================================================================

CREATE TABLE Clase (
    id_clase       INT AUTO_INCREMENT PRIMARY KEY,
    nombre         VARCHAR(30) NOT NULL,
    vida_base      INT NOT NULL,
    capacidad_base INT NOT NULL,
    danio_base     INT NOT NULL,
    CONSTRAINT uq_clase_nombre UNIQUE (nombre),
    CONSTRAINT chk_clase_vida  CHECK (vida_base > 0),
    CONSTRAINT chk_clase_cap   CHECK (capacidad_base > 0),
    CONSTRAINT chk_clase_danio CHECK (danio_base > 0)
) ENGINE=InnoDB;

CREATE TABLE Sala (
    id_sala  INT AUTO_INCREMENT PRIMARY KEY,
    nombre   VARCHAR(50) NOT NULL,
    es_final BOOLEAN NOT NULL DEFAULT 0,
    CONSTRAINT uq_sala_nombre UNIQUE (nombre)
) ENGINE=InnoDB;

CREATE TABLE Monstruo (
    id_monstruo    INT AUTO_INCREMENT PRIMARY KEY,
    nombre         VARCHAR(50) NOT NULL,
    vida           INT NOT NULL,
    danio          INT NOT NULL,
    exp_recompensa INT NOT NULL,
    es_jefe        BOOLEAN NOT NULL DEFAULT 0,
    id_sala        INT NOT NULL,
    CONSTRAINT uq_monstruo_sala UNIQUE (id_sala),                 -- R5
    CONSTRAINT fk_monstruo_sala FOREIGN KEY (id_sala) REFERENCES Sala(id_sala) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_mon_vida  CHECK (vida > 0),
    CONSTRAINT chk_mon_danio CHECK (danio > 0),
    CONSTRAINT chk_mon_exp   CHECK (exp_recompensa >= 0)
) ENGINE=InnoDB;

CREATE TABLE Personaje (
    id_personaje    INT AUTO_INCREMENT PRIMARY KEY,
    nombre          VARCHAR(30) NOT NULL,
    id_clase        INT NOT NULL,
    id_sala_actual  INT NOT NULL,
    vida_maxima     INT NOT NULL,
    vida_actual     INT NOT NULL,
    experiencia     INT NOT NULL DEFAULT 0,
    capacidad_carga INT NOT NULL,
    estado          VARCHAR(10) NOT NULL DEFAULT 'Activo',
    CONSTRAINT uq_pers_nombre UNIQUE (nombre),
    CONSTRAINT fk_pers_clase FOREIGN KEY (id_clase) REFERENCES Clase(id_clase) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT fk_pers_sala  FOREIGN KEY (id_sala_actual) REFERENCES Sala(id_sala) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_pers_vidamax CHECK (vida_maxima > 0),
    CONSTRAINT chk_pers_vida    CHECK (vida_actual BETWEEN 0 AND vida_maxima),   -- R3
    CONSTRAINT chk_pers_exp     CHECK (experiencia >= 0),
    CONSTRAINT chk_pers_cap     CHECK (capacidad_carga > 0),
    CONSTRAINT chk_pers_estado  CHECK (estado IN ('Activo', 'Muerto', 'Gano')),
    -- Coherencia: con 0 de vida el personaje solo puede estar Muerto.
    CONSTRAINT chk_pers_muerto  CHECK (vida_actual > 0 OR estado = 'Muerto')
) ENGINE=InnoDB;

CREATE TABLE Item (
    id_item INT AUTO_INCREMENT PRIMARY KEY,
    nombre  VARCHAR(50) NOT NULL,
    tipo    VARCHAR(15) NOT NULL,
    peso    INT NOT NULL,
    poder   INT NOT NULL DEFAULT 0,
    CONSTRAINT uq_item_nombre UNIQUE (nombre),
    CONSTRAINT chk_item_tipo  CHECK (tipo IN ('Arma', 'Pocion', 'Armadura')),
    CONSTRAINT chk_item_peso  CHECK (peso > 0),
    CONSTRAINT chk_item_poder CHECK (poder >= 0)
) ENGINE=InnoDB;

-- N:M con atributo propio
CREATE TABLE Inventario (
    id_personaje INT NOT NULL,
    id_item      INT NOT NULL,
    cantidad     INT NOT NULL,
    PRIMARY KEY (id_personaje, id_item),
    CONSTRAINT fk_inv_pers FOREIGN KEY (id_personaje) REFERENCES Personaje(id_personaje) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_inv_item FOREIGN KEY (id_item) REFERENCES Item(id_item) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_inv_cant CHECK (cantidad > 0)                              -- R6
) ENGINE=InnoDB;

-- N:M con atributo propio
CREATE TABLE Botin (
    id_monstruo INT NOT NULL,
    id_item     INT NOT NULL,
    cantidad    INT NOT NULL,
    PRIMARY KEY (id_monstruo, id_item),
    CONSTRAINT fk_botin_mon  FOREIGN KEY (id_monstruo) REFERENCES Monstruo(id_monstruo) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_botin_item FOREIGN KEY (id_item) REFERENCES Item(id_item) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_botin_cant CHECK (cantidad > 0)
) ENGINE=InnoDB;

-- Relación reflexiva N:M sobre Sala (pasillos dirigidos)
CREATE TABLE ConexionSala (
    id_sala_origen  INT NOT NULL,
    id_sala_destino INT NOT NULL,
    direccion       VARCHAR(10) NOT NULL,
    PRIMARY KEY (id_sala_origen, id_sala_destino),
    CONSTRAINT fk_con_origen  FOREIGN KEY (id_sala_origen)  REFERENCES Sala(id_sala) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT fk_con_destino FOREIGN KEY (id_sala_destino) REFERENCES Sala(id_sala) ON DELETE CASCADE ON UPDATE RESTRICT,
    CONSTRAINT chk_con_distintas  CHECK (id_sala_origen <> id_sala_destino),
    CONSTRAINT chk_con_direccion  CHECK (direccion IN ('Norte', 'Sur', 'Este', 'Oeste'))
) ENGINE=InnoDB;

CREATE TABLE Combate (
    id_combate   INT AUTO_INCREMENT PRIMARY KEY,
    id_personaje INT NOT NULL,
    id_monstruo  INT NOT NULL,
    fecha_hora   DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resultado    VARCHAR(10) NOT NULL,
    CONSTRAINT uq_combate_pers_mon UNIQUE (id_personaje, id_monstruo),
    CONSTRAINT fk_comb_pers FOREIGN KEY (id_personaje) REFERENCES Personaje(id_personaje) ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_comb_mon  FOREIGN KEY (id_monstruo)  REFERENCES Monstruo(id_monstruo) ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_comb_res CHECK (resultado IN ('Victoria', 'Derrota'))
) ENGINE=InnoDB;

-- =====================================================================
-- 2. TRIGGERS (reglas que un CHECK no puede expresar porque miran otras tablas)
-- =====================================================================
DELIMITER $$

-- R1: el peso total del inventario no puede superar la capacidad de carga.
CREATE TRIGGER trg_inventario_bi BEFORE INSERT ON Inventario
FOR EACH ROW
BEGIN
    DECLARE v_cap   INT;
    DECLARE v_peso  INT;
    DECLARE v_total INT;

    SELECT capacidad_carga INTO v_cap  FROM Personaje WHERE id_personaje = NEW.id_personaje;
    SELECT peso            INTO v_peso FROM Item      WHERE id_item      = NEW.id_item;
    SELECT COALESCE(SUM(i.peso * inv.cantidad), 0) INTO v_total
      FROM Inventario inv
      JOIN Item i ON i.id_item = inv.id_item
     WHERE inv.id_personaje = NEW.id_personaje;

    IF v_total + v_peso * NEW.cantidad > v_cap THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'R1: el inventario superaria la capacidad de carga del personaje';
    END IF;
END$$

CREATE TRIGGER trg_inventario_bu BEFORE UPDATE ON Inventario
FOR EACH ROW
BEGIN
    DECLARE v_cap   INT;
    DECLARE v_peso  INT;
    DECLARE v_otros INT;

    IF NEW.cantidad > OLD.cantidad THEN
        SELECT capacidad_carga INTO v_cap  FROM Personaje WHERE id_personaje = NEW.id_personaje;
        SELECT peso            INTO v_peso FROM Item      WHERE id_item      = NEW.id_item;
        SELECT COALESCE(SUM(i.peso * inv.cantidad), 0) INTO v_otros
          FROM Inventario inv
          JOIN Item i ON i.id_item = inv.id_item
         WHERE inv.id_personaje = NEW.id_personaje
           AND inv.id_item <> NEW.id_item;

        IF v_otros + v_peso * NEW.cantidad > v_cap THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'R1: el inventario superaria la capacidad de carga del personaje';
        END IF;
    END IF;
END$$

-- R4: solo se pasa a una sala conectada con la actual, y solo si el
-- personaje ya derroto al monstruo de la sala actual.
CREATE TRIGGER trg_personaje_bu BEFORE UPDATE ON Personaje
FOR EACH ROW
BEGIN
    IF NEW.id_sala_actual <> OLD.id_sala_actual THEN
        IF OLD.estado <> 'Activo' THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'R4: un personaje que termino su partida no puede moverse';
        END IF;

        IF NOT EXISTS (SELECT 1 FROM ConexionSala
                        WHERE id_sala_origen  = OLD.id_sala_actual
                          AND id_sala_destino = NEW.id_sala_actual) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'R4: la sala destino no esta conectada con la sala actual';
        END IF;

        IF NOT EXISTS (SELECT 1
                         FROM Combate c
                         JOIN Monstruo m ON m.id_monstruo = c.id_monstruo
                        WHERE c.id_personaje = OLD.id_personaje
                          AND m.id_sala      = OLD.id_sala_actual
                          AND c.resultado    = 'Victoria') THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'R4: primero hay que derrotar al monstruo de la sala actual';
        END IF;
    END IF;
END$$

DELIMITER ;

-- =====================================================================
-- 3. VISTAS (alimentan las pantallas del juego)
-- =====================================================================

CREATE VIEW v_estado_personaje AS
SELECT p.id_personaje,
       p.nombre,
       c.nombre                                   AS clase,
       1 + p.experiencia DIV 100                  AS nivel,
       p.experiencia,
       p.vida_actual,
       p.vida_maxima,
       s.id_sala                                  AS id_sala_actual,
       s.nombre                                   AS sala_actual,
       p.estado,
       p.capacidad_carga,
       COALESCE(SUM(i.peso * inv.cantidad), 0)    AS peso_actual
  FROM Personaje p
  JOIN Clase c ON c.id_clase = p.id_clase
  JOIN Sala  s ON s.id_sala  = p.id_sala_actual
  LEFT JOIN Inventario inv ON inv.id_personaje = p.id_personaje
  LEFT JOIN Item i         ON i.id_item        = inv.id_item
 GROUP BY p.id_personaje, p.nombre, c.nombre, p.experiencia, p.vida_actual,
          p.vida_maxima, s.id_sala, s.nombre, p.estado, p.capacidad_carga;

CREATE VIEW v_stats_combate AS
SELECT p.id_personaje,
       c.danio_base + 2 * (p.experiencia DIV 100)
           + COALESCE(MAX(CASE WHEN i.tipo = 'Arma' THEN i.poder END), 0)     AS danio_total,
       COALESCE(SUM(CASE WHEN i.tipo = 'Armadura' THEN i.poder END), 0)        AS defensa
  FROM Personaje p
  JOIN Clase c ON c.id_clase = p.id_clase
  LEFT JOIN Inventario inv ON inv.id_personaje = p.id_personaje
  LEFT JOIN Item i         ON i.id_item        = inv.id_item
 GROUP BY p.id_personaje, c.danio_base, p.experiencia;

CREATE VIEW v_ranking AS
SELECT p.id_personaje,
       p.nombre,
       c.nombre                          AS clase,
       1 + p.experiencia DIV 100         AS nivel,
       p.experiencia,
       p.estado,
       (SELECT COUNT(*) FROM Combate co
         WHERE co.id_personaje = p.id_personaje AND co.resultado = 'Victoria') AS victorias
  FROM Personaje p
  JOIN Clase c ON c.id_clase = p.id_clase;

-- =====================================================================
-- 4. PROCEDIMIENTOS (acciones del juego; cada una es una transaccion)
-- =====================================================================
DELIMITER $$

CREATE PROCEDURE sp_crear_personaje(IN p_nombre VARCHAR(30), IN p_id_clase INT,
                                    OUT p_id_personaje INT)
BEGIN
    DECLARE v_sala_inicial INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
    SELECT MIN(id_sala) INTO v_sala_inicial FROM Sala;

    INSERT INTO Personaje (nombre, id_clase, id_sala_actual, vida_maxima, vida_actual, capacidad_carga)
    SELECT p_nombre, c.id_clase, v_sala_inicial, c.vida_base, c.vida_base, c.capacidad_base
      FROM Clase c
     WHERE c.id_clase = p_id_clase;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La clase indicada no existe';
    END IF;
    SET p_id_personaje = LAST_INSERT_ID();

    INSERT INTO Inventario (id_personaje, id_item, cantidad)
    SELECT p_id_personaje, id_item, 1 FROM Item WHERE nombre = 'Daga oxidada'
    UNION ALL
    SELECT p_id_personaje, id_item, 2 FROM Item WHERE nombre = 'Racion de viaje';
    COMMIT;
END$$

CREATE PROCEDURE sp_mover(IN p_id_personaje INT, IN p_id_sala_destino INT)
BEGIN
    UPDATE Personaje SET id_sala_actual = p_id_sala_destino
     WHERE id_personaje = p_id_personaje;
END$$

CREATE PROCEDURE sp_combatir(IN p_id_personaje INT)
BEGIN
    DECLARE v_sala    INT;
    DECLARE v_estado  VARCHAR(10);
    DECLARE v_vida    INT;
    DECLARE v_id_mon  INT;
    DECLARE v_mvida   INT;
    DECLARE v_mdanio  INT;
    DECLARE v_exp     INT;
    DECLARE v_jefe    TINYINT;
    DECLARE v_danio   INT;
    DECLARE v_def     INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT id_sala_actual, estado, vida_actual
      INTO v_sala, v_estado, v_vida
      FROM Personaje
     WHERE id_personaje = p_id_personaje
       FOR UPDATE;

    IF v_estado IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El personaje no existe';
    END IF;
    IF v_estado <> 'Activo' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'La partida de este personaje ya termino';
    END IF;

    SELECT id_monstruo, vida, danio, exp_recompensa, es_jefe
      INTO v_id_mon, v_mvida, v_mdanio, v_exp, v_jefe
      FROM Monstruo
     WHERE id_sala = v_sala;

    IF EXISTS (SELECT 1 FROM Combate
                WHERE id_personaje = p_id_personaje AND id_monstruo = v_id_mon) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El monstruo de esta sala ya fue derrotado';
    END IF;

    SELECT danio_total, defensa INTO v_danio, v_def
      FROM v_stats_combate
     WHERE id_personaje = p_id_personaje;

    WHILE v_mvida > 0 AND v_vida > 0 DO
        SET v_mvida = v_mvida - v_danio;
        IF v_mvida > 0 THEN
            SET v_vida = GREATEST(0, v_vida - GREATEST(1, v_mdanio - v_def));
        END IF;
    END WHILE;

    IF v_vida > 0 THEN
        INSERT INTO Combate (id_personaje, id_monstruo, resultado)
        VALUES (p_id_personaje, v_id_mon, 'Victoria');

        UPDATE Personaje
           SET vida_actual = v_vida,
               experiencia = experiencia + v_exp,
               estado      = IF(v_jefe = 1, 'Gano', 'Activo')
         WHERE id_personaje = p_id_personaje;

        INSERT INTO Inventario (id_personaje, id_item, cantidad)
        SELECT p_id_personaje, b.id_item, b.cantidad
          FROM Botin b
         WHERE b.id_monstruo = v_id_mon
        ON DUPLICATE KEY UPDATE cantidad = Inventario.cantidad + VALUES(cantidad);
    ELSE
        INSERT INTO Combate (id_personaje, id_monstruo, resultado)
        VALUES (p_id_personaje, v_id_mon, 'Derrota');

        UPDATE Personaje SET vida_actual = 0, estado = 'Muerto'
         WHERE id_personaje = p_id_personaje;
    END IF;

    COMMIT;
END$$

CREATE PROCEDURE sp_usar_pocion(IN p_id_personaje INT, IN p_id_item INT)
BEGIN
    DECLARE v_estado VARCHAR(10);
    DECLARE v_tipo   VARCHAR(15);
    DECLARE v_poder  INT;
    DECLARE v_cant   INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT estado INTO v_estado FROM Personaje
     WHERE id_personaje = p_id_personaje FOR UPDATE;
    IF v_estado IS NULL OR v_estado <> 'Activo' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El personaje no existe o ya termino su partida';
    END IF;

    SELECT tipo, poder INTO v_tipo, v_poder FROM Item WHERE id_item = p_id_item;
    IF v_tipo IS NULL OR v_tipo <> 'Pocion' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Ese item no es una pocion';
    END IF;

    SELECT cantidad INTO v_cant FROM Inventario
     WHERE id_personaje = p_id_personaje AND id_item = p_id_item FOR UPDATE;
    IF v_cant IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El personaje no tiene ese item';
    END IF;

    IF v_cant = 1 THEN
        DELETE FROM Inventario WHERE id_personaje = p_id_personaje AND id_item = p_id_item;
    ELSE
        UPDATE Inventario SET cantidad = cantidad - 1
         WHERE id_personaje = p_id_personaje AND id_item = p_id_item;
    END IF;

    UPDATE Personaje SET vida_actual = LEAST(vida_maxima, vida_actual + v_poder)
     WHERE id_personaje = p_id_personaje;

    COMMIT;
END$$

CREATE PROCEDURE sp_descartar_item(IN p_id_personaje INT, IN p_id_item INT, IN p_cantidad INT)
BEGIN
    DECLARE v_estado VARCHAR(10);
    DECLARE v_cant   INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
    SELECT estado INTO v_estado FROM Personaje
     WHERE id_personaje = p_id_personaje FOR UPDATE;
    IF v_estado IS NULL OR v_estado <> 'Activo' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'El personaje no existe o ya termino su partida';
    END IF;

    SELECT cantidad INTO v_cant FROM Inventario
     WHERE id_personaje = p_id_personaje AND id_item = p_id_item FOR UPDATE;
    IF v_cant IS NULL OR p_cantidad < 1 OR p_cantidad > v_cant THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cantidad invalida o item que el personaje no tiene';
    END IF;

    IF p_cantidad = v_cant THEN
        DELETE FROM Inventario WHERE id_personaje = p_id_personaje AND id_item = p_id_item;
    ELSE
        UPDATE Inventario SET cantidad = cantidad - p_cantidad
         WHERE id_personaje = p_id_personaje AND id_item = p_id_item;
    END IF;
    COMMIT;
END$$

CREATE PROCEDURE sp_demo_saqueo_fallido(IN p_id_personaje INT)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SELECT 'ROLLBACK ejecutado: el saqueo fallo y no quedo ningun item a medias' AS resultado;
    END;

    START TRANSACTION;
    INSERT INTO Inventario (id_personaje, id_item, cantidad)
    SELECT p_id_personaje, id_item, 1 FROM Item WHERE nombre = 'Pocion mayor'
    ON DUPLICATE KEY UPDATE cantidad = Inventario.cantidad + 1;

    INSERT INTO Inventario (id_personaje, id_item, cantidad)
    SELECT p_id_personaje, id_item, 50 FROM Item WHERE nombre = 'Hacha de guerra'
    ON DUPLICATE KEY UPDATE cantidad = Inventario.cantidad + 50;
    COMMIT;
    SELECT 'COMMIT: el saqueo entro completo' AS resultado;
END$$

DELIMITER ;

-- =====================================================================
-- 5. DATOS SEMILLA (contenido del juego)
-- =====================================================================

INSERT INTO Clase (nombre, vida_base, capacidad_base, danio_base) VALUES
 ('Guerrero', 120, 50, 14),
 ('Mago',      80, 35, 20),
 ('Arquero',  100, 40, 16);

INSERT INTO Sala (id_sala, nombre, es_final) VALUES
 ( 1, 'Entrada de la mazmorra', 0),
 ( 2, 'Pasillo de antorchas',   0),
 ( 3, 'Cripta olvidada',        0),
 ( 4, 'Bosque subterraneo',     0),
 ( 5, 'Mina abandonada',        0),
 ( 6, 'Biblioteca maldita',     0),
 ( 7, 'Pantano venenoso',       0),
 ( 8, 'Armeria rota',           0),
 ( 9, 'Lago negro',             0),
 (10, 'Santuario caido',        0),
 (11, 'Forja de ceniza',        0),
 (12, 'Galeria de espejos',     0),
 (13, 'Puente de huesos',       0),
 (14, 'Antesala del trono',     0),
 (15, 'Guarida del dragon',     1);

INSERT INTO ConexionSala (id_sala_origen, id_sala_destino, direccion) VALUES
 ( 1,  2, 'Norte'),
 ( 2,  3, 'Este'),
 ( 2,  4, 'Norte'),
 ( 3,  5, 'Este'),
 ( 3,  6, 'Norte'),
 ( 4,  7, 'Norte'),
 ( 5,  8, 'Norte'),
 ( 6,  9, 'Norte'),
 ( 7, 10, 'Este'),
 ( 8, 11, 'Este'),
 ( 9, 12, 'Norte'),
 (10, 13, 'Este'),
 (11, 13, 'Norte'),
 (12, 14, 'Norte'),
 (13, 14, 'Este'),
 (14, 15, 'Norte');

INSERT INTO ConexionSala (id_sala_origen, id_sala_destino, direccion)
SELECT id_sala_destino, id_sala_origen,
       CASE direccion WHEN 'Norte' THEN 'Sur'
                      WHEN 'Sur'   THEN 'Norte'
                      WHEN 'Este'  THEN 'Oeste'
                      ELSE 'Este' END
  FROM ConexionSala;

INSERT INTO Monstruo (id_monstruo, nombre, vida, danio, exp_recompensa, es_jefe, id_sala) VALUES
 ( 1, 'Rata gigante',          18,  4,  30, 0,  1),
 ( 2, 'Murcielago sombrio',    24,  6,  35, 0,  2),
 ( 3, 'Esqueleto guardian',    36,  8,  45, 0,  3),
 ( 4, 'Arana de cueva',        32,  9,  45, 0,  4),
 ( 5, 'Goblin minero',         40, 10,  50, 0,  5),
 ( 6, 'Bibliotecario fantasma',38, 11,  55, 0,  6),
 ( 7, 'Sapo venenoso',         44, 11,  55, 0,  7),
 ( 8, 'Armadura embrujada',    60, 12,  60, 0,  8),
 ( 9, 'Kraken menor',          62, 14,  70, 0,  9),
 (10, 'Sacerdote caido',       56, 15,  70, 0, 10),
 (11, 'Golem de ceniza',       80, 14,  80, 0, 11),
 (12, 'Reflejo maldito',       70, 16,  80, 0, 12),
 (13, 'Troll de los huesos',   90, 17,  90, 0, 13),
 (14, 'Caballero del trono',  100, 18, 100, 0, 14),
 (15, 'Dragon ancestral',     150, 22,   0, 1, 15);

INSERT INTO Item (id_item, nombre, tipo, peso, poder) VALUES
 ( 1, 'Daga oxidada',      'Arma',      2,  3),
 ( 2, 'Baston de roble',   'Arma',      4,  6),
 ( 3, 'Espada de hierro',  'Arma',      7,  9),
 ( 4, 'Arco de caza',      'Arma',      5,  8),
 ( 5, 'Hacha de guerra',   'Arma',     10, 13),
 ( 6, 'Espada runica',     'Arma',      8, 18),
 ( 7, 'Tunica de cuero',   'Armadura',  3,  1),
 ( 8, 'Casco de bronce',   'Armadura',  5,  2),
 ( 9, 'Cota de malla',     'Armadura', 12,  3),
 (10, 'Peto de acero',     'Armadura', 18,  5),
 (11, 'Armadura runica',   'Armadura', 20,  7),
 (12, 'Racion de viaje',   'Pocion',    1,  8),
 (13, 'Pocion menor',      'Pocion',    1, 15),
 (14, 'Tonico de hierbas', 'Pocion',    1, 25),
 (15, 'Pocion mayor',      'Pocion',    2, 35),
 (16, 'Elixir de dragon',  'Pocion',    3, 60);

INSERT INTO Botin (id_monstruo, id_item, cantidad) VALUES
 ( 1, 13, 1),
 ( 2,  7, 1), ( 2, 13, 1),
 ( 3,  3, 1),
 ( 4, 13, 2),
 ( 5,  8, 1), ( 5, 14, 1),
 ( 6,  2, 1), ( 6, 13, 1),
 ( 7,  4, 1), ( 7, 14, 1),
 ( 8,  9, 1),
 ( 9, 15, 1),
 (10, 15, 1), (10, 14, 1),
 (11,  5, 1),
 (12, 10, 1),
 (13, 15, 1),
 (14, 11, 1), (14,  6, 1),
 (15, 16, 1);

CALL sp_crear_personaje('Aldric', 1, @id_aldric);
CALL sp_crear_personaje('Mirel',  2, @id_mirel);
CALL sp_crear_personaje('Sylva',  3, @id_sylva);
CALL sp_crear_personaje('Thorn',  1, @id_thorn);
CALL sp_crear_personaje('Luna',   2, @id_luna);
CALL sp_crear_personaje('Kael',   3, @id_kael);

CALL sp_combatir(@id_aldric); CALL sp_mover(@id_aldric, 2);
CALL sp_combatir(@id_aldric); CALL sp_mover(@id_aldric, 4);
CALL sp_combatir(@id_aldric); CALL sp_mover(@id_aldric, 7);
CALL sp_combatir(@id_aldric);

CALL sp_combatir(@id_mirel); CALL sp_mover(@id_mirel, 2);
CALL sp_combatir(@id_mirel); CALL sp_mover(@id_mirel, 3);
CALL sp_combatir(@id_mirel);

CALL sp_combatir(@id_sylva); CALL sp_mover(@id_sylva, 2);
CALL sp_combatir(@id_sylva);

CALL sp_combatir(@id_thorn); CALL sp_mover(@id_thorn, 2);
CALL sp_combatir(@id_thorn); CALL sp_mover(@id_thorn, 3);
CALL sp_combatir(@id_thorn); CALL sp_mover(@id_thorn, 5);
CALL sp_combatir(@id_thorn); CALL sp_mover(@id_thorn, 8);
CALL sp_combatir(@id_thorn); CALL sp_mover(@id_thorn, 11);
CALL sp_combatir(@id_thorn); CALL sp_mover(@id_thorn, 13);
CALL sp_combatir(@id_thorn); CALL sp_mover(@id_thorn, 14);
CALL sp_combatir(@id_thorn);

-- =====================================================================
-- 6. CONSULTAS (10), cada una con su enunciado
-- =====================================================================

-- Q1. Estado de cada personaje: clase, sala donde esta y peso que carga.
SELECT p.nombre, c.nombre AS clase, s.nombre AS sala_actual, p.estado,
       COALESCE(SUM(i.peso * inv.cantidad), 0) AS peso_cargado, p.capacidad_carga
  FROM Personaje p
  JOIN Clase c ON c.id_clase = p.id_clase
  JOIN Sala  s ON s.id_sala  = p.id_sala_actual
  LEFT JOIN Inventario inv ON inv.id_personaje = p.id_personaje
  LEFT JOIN Item i         ON i.id_item = inv.id_item
 GROUP BY p.id_personaje, p.nombre, c.nombre, s.nombre, p.estado, p.capacidad_carga
 ORDER BY p.id_personaje;

-- Q2. Botin completo: que monstruo, en que sala, suelta que item y cuantos.
SELECT s.nombre AS sala, m.nombre AS monstruo, i.nombre AS item, b.cantidad
  FROM Monstruo m
  JOIN Sala  s ON s.id_sala = m.id_sala
  JOIN Botin b ON b.id_monstruo = m.id_monstruo
  JOIN Item  i ON i.id_item = b.id_item
 ORDER BY s.id_sala, i.nombre;

-- Q3. ANTI-JOIN: monstruos que ningun personaje derroto todavia, con su sala.
SELECT m.nombre AS monstruo, s.nombre AS sala
  FROM Monstruo m
  JOIN Sala s ON s.id_sala = m.id_sala
  LEFT JOIN Combate c ON c.id_monstruo = m.id_monstruo AND c.resultado = 'Victoria'
 WHERE c.id_combate IS NULL
 ORDER BY s.id_sala;

-- Q4. ANTI-JOIN: items que no se consiguen como botin de ningun monstruo.
SELECT i.nombre, i.tipo
  FROM Item i
  LEFT JOIN Botin b ON b.id_item = i.id_item
 WHERE b.id_monstruo IS NULL;

-- Q5. SUBCONSULTA ESCALAR: personajes con mas experiencia que el promedio.
SELECT p.nombre, c.nombre AS clase, s.nombre AS sala_actual, p.experiencia,
       (SELECT ROUND(AVG(experiencia), 1) FROM Personaje) AS promedio_general
  FROM Personaje p
  JOIN Clase c ON c.id_clase = p.id_clase
  JOIN Sala  s ON s.id_sala  = p.id_sala_actual
 WHERE p.experiencia > (SELECT AVG(experiencia) FROM Personaje)
 ORDER BY p.experiencia DESC;

-- Q6. GROUP BY + HAVING: clases cuyos personajes acumulan 3 o mas victorias.
SELECT c.nombre AS clase, COUNT(DISTINCT p.id_personaje) AS personajes,
       COUNT(co.id_combate) AS victorias
  FROM Clase c
  JOIN Personaje p ON p.id_clase = c.id_clase
  JOIN Combate co  ON co.id_personaje = p.id_personaje AND co.resultado = 'Victoria'
 GROUP BY c.id_clase, c.nombre
HAVING COUNT(co.id_combate) >= 3
 ORDER BY victorias DESC;

-- Q7. Ocupacion de la mochila: porcentaje de la capacidad usada por cada personaje.
SELECT p.nombre, SUM(i.peso * inv.cantidad) AS peso_cargado, p.capacidad_carga,
       ROUND(100 * SUM(i.peso * inv.cantidad) / p.capacidad_carga, 1) AS pct_ocupado
  FROM Personaje p
  JOIN Inventario inv ON inv.id_personaje = p.id_personaje
  JOIN Item i         ON i.id_item = inv.id_item
 GROUP BY p.id_personaje, p.nombre, p.capacidad_carga
 ORDER BY pct_ocupado DESC;

-- Q8. RELACION REFLEXIVA: salas a las que se llega en dos pasillos desde la Entrada.
SELECT s0.nombre AS desde, s1.nombre AS pasando_por, s2.nombre AS llega_a
  FROM Sala s0
  JOIN ConexionSala c1 ON c1.id_sala_origen  = s0.id_sala
  JOIN Sala s1         ON s1.id_sala         = c1.id_sala_destino
  JOIN ConexionSala c2 ON c2.id_sala_origen  = s1.id_sala
  JOIN Sala s2         ON s2.id_sala         = c2.id_sala_destino
 WHERE s0.id_sala = 1
   AND s2.id_sala <> s0.id_sala;

-- Q9. Monstruos que mataron personajes: cuantas derrotas causo cada uno.
SELECT m.nombre AS monstruo, s.nombre AS sala, COUNT(*) AS personajes_vencidos
  FROM Combate co
  JOIN Monstruo m ON m.id_monstruo = co.id_monstruo
  JOIN Sala s     ON s.id_sala = m.id_sala
 WHERE co.resultado = 'Derrota'
 GROUP BY m.id_monstruo, m.nombre, s.nombre
 ORDER BY personajes_vencidos DESC;

-- Q10. SUBCONSULTA CORRELACIONADA: el personaje con mas experiencia de cada clase.
SELECT c.nombre AS clase, p.nombre AS personaje, p.experiencia, s.nombre AS sala_actual
  FROM Personaje p
  JOIN Clase c ON c.id_clase = p.id_clase
  JOIN Sala  s ON s.id_sala  = p.id_sala_actual
 WHERE p.experiencia = (SELECT MAX(p2.experiencia)
                          FROM Personaje p2
                         WHERE p2.id_clase = p.id_clase)
 ORDER BY c.nombre;

-- =====================================================================
-- 7. VISTAS EN USO
-- =====================================================================
SELECT * FROM v_ranking
 ORDER BY (estado = 'Gano') DESC, victorias DESC, experiencia DESC;

SELECT * FROM v_estado_personaje WHERE nombre = 'Aldric';

-- =====================================================================
-- 8. TRANSACCIONES: COMMIT y ROLLBACK
-- =====================================================================
SELECT 'Antes' AS momento, COALESCE(SUM(inv.cantidad), 0) AS pociones_mayores
  FROM Inventario inv JOIN Item i ON i.id_item = inv.id_item
 WHERE inv.id_personaje = @id_luna AND i.nombre = 'Pocion mayor';

CALL sp_demo_saqueo_fallido(@id_luna);

SELECT 'Despues' AS momento, COALESCE(SUM(inv.cantidad), 0) AS pociones_mayores
  FROM Inventario inv JOIN Item i ON i.id_item = inv.id_item
 WHERE inv.id_personaje = @id_luna AND i.nombre = 'Pocion mayor';
