/*
===============================================================================
  PROYECTO FINAL — CONSULTORIA DE DATOS SENIOR
  Caso Empresarial: NovaTech Retail — Data Mart de Ventas, ETL y Capa BI
  Motor: SQL Server (T-SQL) | Base de datos: DWH_NovaTech_PF
  Esquemas: raw (fuentes transaccionales) | dm_ventas (Data Mart Estrella + BI)
  Autor: Angel David Gonzalez Mancia
===============================================================================
  Estructura del script:
    - Preparacion de base de datos, esquemas y capa fuente (100,000 registros crudos)
    - Fase 1: Modelado Dimensional (Esquema Estrella: 1 Fact + 4 Dimensiones + Integridad)
    - Fase 2: Proceso ETL (Limpieza de nulos, estandarizacion, calculo de Margen e idempotencia)
    - Fase 3: Optimizacion (Indices de cobertura, Vista Indexada/Materializada y comparativa)
    - Fase 4: Capa de Visualizacion (Vistas BI y validacion de los 4 KPIs estrategicos)
===============================================================================
*/

-- ============================================================================
-- 0. PREPARACION DEL ENTORNO Y FUENTES TRANSACCIONALES CRUDAS (ESQUEMA RAW)
-- ============================================================================
IF DB_ID(N'DWH_NovaTech_PF') IS NULL
BEGIN
    CREATE DATABASE DWH_NovaTech_PF;
END;
GO

USE DWH_NovaTech_PF;
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'raw')
    EXEC(N'CREATE SCHEMA raw');

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'dm_ventas')
    EXEC(N'CREATE SCHEMA dm_ventas');
GO

-- Recrea las tablas fuente crudas (simulan exportaciones de ERP con suciedad real)
DROP TABLE IF EXISTS raw.ventas_origen;
DROP TABLE IF EXISTS raw.productos_origen;
DROP TABLE IF EXISTS raw.sucursales_origen;
DROP TABLE IF EXISTS raw.clientes_origen;
GO

CREATE TABLE raw.productos_origen (
    producto_id     VARCHAR(20)   NOT NULL,
    nombre_producto VARCHAR(100)  NOT NULL,
    categoria       VARCHAR(60)   NULL,
    marca           VARCHAR(50)   NOT NULL,
    precio_lista    DECIMAL(12,2) NOT NULL,
    costo_estandar  DECIMAL(12,2) NOT NULL
);

CREATE TABLE raw.sucursales_origen (
    sucursal_id     VARCHAR(20) NOT NULL,
    nombre_sucursal VARCHAR(80) NOT NULL,
    ciudad          VARCHAR(60) NOT NULL,
    region          VARCHAR(40) NOT NULL,
    canal           VARCHAR(30) NOT NULL
);

CREATE TABLE raw.clientes_origen (
    cliente_id     VARCHAR(20)  NOT NULL,
    nombre_cliente VARCHAR(100) NOT NULL,
    segmento       VARCHAR(30)  NULL
);

-- Tabla transaccional en bruto (Heap sin indices para benchmark de Fase 3)
CREATE TABLE raw.ventas_origen (
    orden_id        VARCHAR(25)   NOT NULL,
    fecha_venta     DATE          NOT NULL,
    producto_id     VARCHAR(20)   NULL,
    sucursal_id     VARCHAR(20)   NOT NULL,
    cliente_id      VARCHAR(20)   NOT NULL,
    estado_orden    VARCHAR(20)   NOT NULL,
    cantidad        INT           NOT NULL,
    precio_unitario DECIMAL(12,2) NULL,
    costo_unitario  DECIMAL(12,2) NOT NULL
);
GO

-- Catalogos fuente con inconsistencias reales (espacios, mayusculas/minusculas y NULL)
INSERT INTO raw.productos_origen (producto_id, nombre_producto, categoria, marca, precio_lista, costo_estandar) VALUES
('PRD-001', '  Laptop ProBook 15  ',       '  computacion ',      'NovaTech',  950.00, 680.00),
('PRD-002', 'Monitor UltraWide 27',        'Computacion',         'VisionPro', 340.00, 225.00),
('PRD-003', 'Desktop Workstation Mini',    'COMPUTACION',         'NovaTech',  780.00, 560.00),
('PRD-004', 'Audifonos ANC Studio',        ' audio ',             'SoundWave', 165.00,  88.00),
('PRD-005', 'Barra de Sonido 5.1',         'Audio',               'SoundWave', 240.00, 135.00),
('PRD-006', 'Microfono Condensador USB',   'AUDIO',               'VoxTech',    95.00,  46.00),
('PRD-007', 'Teclado Mecanico RGB',        'perifericos ',        'KeyForce',   85.00,  42.00),
('PRD-008', 'Mouse Ergonomico Wireless',   'Perifericos',         'KeyForce',   48.00,  21.00),
('PRD-009', 'Hub USB-C 8 en 1',            '  PERIFERICOS',       'LinkPlus',   55.00,  24.00),
('PRD-010', 'Camara Seguridad WiFi 2K',    'hogar inteligente',   'SafeHome',   72.00,  36.00),
('PRD-011', 'Enchufe Inteligente Pack 4',  'Hogar Inteligente ',  'SafeHome',   44.00,  19.00),
('PRD-012', 'Foco LED Smart Multicolor',   NULL,                  'SafeHome',   28.00,  13.00);

INSERT INTO raw.sucursales_origen (sucursal_id, nombre_sucursal, ciudad, region, canal) VALUES
('SUC-01', '  Sucursal Central  ', 'San Salvador', ' centro ',  'Tienda Fisica'),
('SUC-02', 'Sucursal Metro',       'San Salvador', 'Centro',    'Tienda Fisica'),
('SUC-03', 'Sucursal Occidente ',  'Santa Ana',    'occidente', 'Tienda Fisica'),
('SUC-04', 'Sucursal Oriente',     'San Miguel',   'ORIENTE',   'Tienda Fisica'),
('SUC-05', 'Sucursal Norte',       'Chalatenango', ' norte ',   'Tienda Fisica'),
('SUC-06', 'Tienda Online Global', 'Nacional',     'Digital',   'E-commerce');

-- Genera 200 clientes origen con segmentos mixtos y nulos controlados
;WITH e1(n) AS (
    SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1
    UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1
),
e2(n) AS (SELECT 1 FROM e1 a CROSS JOIN e1 b),
cli_nums AS (
    SELECT TOP (200) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS cid
    FROM e2 a CROSS JOIN e1 b
)
INSERT INTO raw.clientes_origen (cliente_id, nombre_cliente, segmento)
SELECT
    'CLI-' + RIGHT('000' + CAST(cid AS VARCHAR(3)), 3),
    'Cliente NovaTech ' + RIGHT('000' + CAST(cid AS VARCHAR(3)), 3),
    CASE cid % 10
        WHEN 0 THEN '  corporativo '
        WHEN 1 THEN 'Corporativo'
        WHEN 2 THEN 'PyME'
        WHEN 3 THEN 'pyme '
        WHEN 4 THEN 'PYME'
        WHEN 5 THEN 'retail '
        WHEN 6 THEN 'Retail'
        WHEN 7 THEN 'RETAIL'
        WHEN 8 THEN ' retail'
        ELSE NULL
    END
FROM cli_nums;

-- Genera 100,000 ordenes transaccionales (2024-01-01 a 2025-12-31) con registros sucios
-- controlados: 2,000 CANCELADO, 800 producto_id NULL, 500 precio NULL, 400 cantidad = 0
;WITH e1(n) AS (
    SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1
    UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1 UNION ALL SELECT 1
),
e2(n) AS (SELECT 1 FROM e1 a CROSS JOIN e1 b),
e3(n) AS (SELECT 1 FROM e2 a CROSS JOIN e2 b),
e4(n) AS (SELECT 1 FROM e3 a CROSS JOIN e1 b),
seq AS (
    SELECT TOP (100000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
    FROM e4
),
base_tx AS (
    SELECT
        n,
        'ORD-' + RIGHT('000000' + CAST(n AS VARCHAR(6)), 6) AS orden_id,
        DATEADD(DAY, (n - 1) % 731, CAST('2024-01-01' AS DATE)) AS fecha_venta,
        CASE WHEN n % 125 = 7 THEN NULL
             ELSE 'PRD-' + RIGHT('000' + CAST((((n * 7) + (n / 12)) % 12) + 1 AS VARCHAR(3)), 3)
        END AS producto_id,
        CASE
            WHEN ((n * 3) + (n / 20)) % 20 < 5  THEN 'SUC-01'
            WHEN ((n * 3) + (n / 20)) % 20 < 8  THEN 'SUC-02'
            WHEN ((n * 3) + (n / 20)) % 20 < 14 THEN 'SUC-06'
            WHEN ((n * 3) + (n / 20)) % 20 < 17 THEN 'SUC-03'
            WHEN ((n * 3) + (n / 20)) % 20 < 19 THEN 'SUC-04'
            ELSE 'SUC-05'
        END AS sucursal_id,
        'CLI-' + RIGHT('000' + CAST((((n * 11) + (n / 7)) % 200) + 1 AS VARCHAR(3)), 3) AS cliente_id,
        CASE WHEN n % 50 = 0 THEN 'CANCELADO' ELSE 'ENTREGADO' END AS estado_orden,
        CASE WHEN n % 250 = 19 THEN 0
             ELSE ((n % 3) + 1)
                + CASE WHEN MONTH(DATEADD(DAY, (n - 1) % 731, CAST('2024-01-01' AS DATE))) IN (11, 12) THEN 1 ELSE 0 END
                + CASE WHEN YEAR(DATEADD(DAY, (n - 1) % 731, CAST('2024-01-01' AS DATE))) = 2025 AND n % 3 = 0 THEN 1 ELSE 0 END
        END AS cantidad
    FROM seq
)
INSERT INTO raw.ventas_origen (
    orden_id, fecha_venta, producto_id, sucursal_id, cliente_id,
    estado_orden, cantidad, precio_unitario, costo_unitario
)
SELECT
    b.orden_id,
    b.fecha_venta,
    b.producto_id,
    b.sucursal_id,
    b.cliente_id,
    b.estado_orden,
    b.cantidad,
    CASE
        WHEN b.n % 200 = 13 THEN NULL
        WHEN YEAR(b.fecha_venta) = 2025 THEN CAST(ISNULL(p.precio_lista, 0) * 1.05 AS DECIMAL(12,2))
        ELSE ISNULL(p.precio_lista, 0)
    END,
    CASE
        WHEN YEAR(b.fecha_venta) = 2025 THEN CAST(ISNULL(p.costo_estandar, 0) * 1.02 AS DECIMAL(12,2))
        ELSE ISNULL(p.costo_estandar, 0)
    END
FROM base_tx b
LEFT JOIN raw.productos_origen p ON p.producto_id = b.producto_id;
GO

-- ============================================================================
-- FASE 1: MODELADO DIMENSIONAL (ESQUEMA ESTRELLA CON RESTRICCIONES DE INTEGRIDAD)
-- ============================================================================
-- Crea 4 dimensiones desnormalizadas y 1 tabla de hechos central con llaves
-- primarias, llaves foraneas, unicidad natural y restricciones CHECK.

IF OBJECT_ID(N'dm_ventas.Dim_Tiempo', N'U') IS NULL
BEGIN
    CREATE TABLE dm_ventas.Dim_Tiempo (
        tiempo_sk     INT         NOT NULL,
        fecha         DATE        NOT NULL,
        anio          SMALLINT    NOT NULL,
        trimestre     TINYINT     NOT NULL CHECK (trimestre BETWEEN 1 AND 4),
        mes           TINYINT     NOT NULL CHECK (mes BETWEEN 1 AND 12),
        anio_mes      CHAR(7)     NOT NULL,
        nombre_mes    VARCHAR(15) NOT NULL,
        es_fin_semana BIT         NOT NULL,
        CONSTRAINT PK_Dim_Tiempo PRIMARY KEY (tiempo_sk),
        CONSTRAINT UQ_Dim_Tiempo_Fecha UNIQUE (fecha)
    );
END;

IF OBJECT_ID(N'dm_ventas.Dim_Producto', N'U') IS NULL
BEGIN
    CREATE TABLE dm_ventas.Dim_Producto (
        producto_sk        INT IDENTITY(1,1) NOT NULL,
        producto_id_origen VARCHAR(20)       NOT NULL,
        nombre_producto    VARCHAR(100)      NOT NULL,
        categoria          VARCHAR(60)       NOT NULL,
        marca              VARCHAR(50)       NOT NULL,
        precio_lista       DECIMAL(12,2)     NOT NULL CHECK (precio_lista >= 0),
        costo_estandar     DECIMAL(12,2)     NOT NULL CHECK (costo_estandar >= 0),
        CONSTRAINT PK_Dim_Producto PRIMARY KEY (producto_sk),
        CONSTRAINT UQ_Dim_Producto_Origen UNIQUE (producto_id_origen)
    );
END;

IF OBJECT_ID(N'dm_ventas.Dim_Sucursal', N'U') IS NULL
BEGIN
    CREATE TABLE dm_ventas.Dim_Sucursal (
        sucursal_sk        INT IDENTITY(1,1) NOT NULL,
        sucursal_id_origen VARCHAR(20)       NOT NULL,
        nombre_sucursal    VARCHAR(80)       NOT NULL,
        ciudad             VARCHAR(60)       NOT NULL,
        region             VARCHAR(40)       NOT NULL,
        canal              VARCHAR(30)       NOT NULL,
        CONSTRAINT PK_Dim_Sucursal PRIMARY KEY (sucursal_sk),
        CONSTRAINT UQ_Dim_Sucursal_Origen UNIQUE (sucursal_id_origen)
    );
END;

IF OBJECT_ID(N'dm_ventas.Dim_Cliente', N'U') IS NULL
BEGIN
    CREATE TABLE dm_ventas.Dim_Cliente (
        cliente_sk        INT IDENTITY(1,1) NOT NULL,
        cliente_id_origen VARCHAR(20)       NOT NULL,
        nombre_cliente    VARCHAR(100)      NOT NULL,
        segmento          VARCHAR(30)       NOT NULL,
        tipo_cliente      VARCHAR(20)       NOT NULL,
        CONSTRAINT PK_Dim_Cliente PRIMARY KEY (cliente_sk),
        CONSTRAINT UQ_Dim_Cliente_Origen UNIQUE (cliente_id_origen)
    );
END;

IF OBJECT_ID(N'dm_ventas.Fact_Ventas', N'U') IS NULL
BEGIN
    CREATE TABLE dm_ventas.Fact_Ventas (
        venta_sk         BIGINT IDENTITY(1,1) NOT NULL,
        tiempo_sk        INT                  NOT NULL,
        producto_sk      INT                  NOT NULL,
        sucursal_sk      INT                  NOT NULL,
        cliente_sk       INT                  NOT NULL,
        orden_id         VARCHAR(25)          NOT NULL,
        cantidad         INT                  NOT NULL CHECK (cantidad > 0),
        precio_unitario  DECIMAL(12,2)        NOT NULL CHECK (precio_unitario >= 0),
        costo_unitario   DECIMAL(12,2)        NOT NULL CHECK (costo_unitario >= 0),
        ingresos_totales DECIMAL(14,2)        NOT NULL CHECK (ingresos_totales >= 0),
        costo_total      DECIMAL(14,2)        NOT NULL CHECK (costo_total >= 0),
        margen_bruto     DECIMAL(14,2)        NOT NULL,
        margen_pct       DECIMAL(6,2)         NULL,
        CONSTRAINT PK_Fact_Ventas          PRIMARY KEY (venta_sk),
        CONSTRAINT UQ_Fact_Ventas_Orden    UNIQUE (orden_id),
        CONSTRAINT FK_Fact_Ventas_Tiempo   FOREIGN KEY (tiempo_sk)   REFERENCES dm_ventas.Dim_Tiempo (tiempo_sk),
        CONSTRAINT FK_Fact_Ventas_Producto FOREIGN KEY (producto_sk) REFERENCES dm_ventas.Dim_Producto (producto_sk),
        CONSTRAINT FK_Fact_Ventas_Sucursal FOREIGN KEY (sucursal_sk) REFERENCES dm_ventas.Dim_Sucursal (sucursal_sk),
        CONSTRAINT FK_Fact_Ventas_Cliente  FOREIGN KEY (cliente_sk)  REFERENCES dm_ventas.Dim_Cliente (cliente_sk)
    );
END;

-- Tabla de auditoria y reconciliacion del proceso ETL
IF OBJECT_ID(N'dm_ventas.etl_control_cargas', N'U') IS NULL
BEGIN
    CREATE TABLE dm_ventas.etl_control_cargas (
        ejecucion_id            INT IDENTITY(1,1) PRIMARY KEY,
        fecha_ejecucion         DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
        filas_leidas_raw        INT          NOT NULL,
        filas_descartadas       INT          NOT NULL,
        filas_validas           INT          NOT NULL,
        filas_nuevas_insertadas INT          NOT NULL,
        total_actual_fact       INT          NOT NULL,
        estado_reconciliacion   VARCHAR(40)  NOT NULL
    );
END;
GO

-- ============================================================================
-- FASE 2: PROCESO ETL (LIMPIEZA, ESTANDARIZACION, MARGEN E IDEMPOTENCIA)
-- ============================================================================
-- Carga dimensiones y hechos dentro de una transaccion atomica.
-- Evita duplicados en re-ejecuciones mediante WHERE NOT EXISTS.
DECLARE @filas_leidas      INT;
DECLARE @filas_validas     INT;
DECLARE @filas_descartadas INT;
DECLARE @filas_nuevas      INT;
DECLARE @total_fact        INT;
DECLARE @estado_ctrl       VARCHAR(40);

BEGIN TRY
    BEGIN TRANSACTION;

    -- 2.1 Carga de Dim_Producto: recorta espacios, pasa a MAYUSCULAS y asigna 'SIN CATEGORIA' a nulos
    INSERT INTO dm_ventas.Dim_Producto (
        producto_id_origen, nombre_producto, categoria, marca, precio_lista, costo_estandar
    )
    SELECT
        p.producto_id,
        LTRIM(RTRIM(p.nombre_producto)),
        UPPER(COALESCE(NULLIF(LTRIM(RTRIM(p.categoria)), ''), 'SIN CATEGORIA')),
        UPPER(LTRIM(RTRIM(p.marca))),
        p.precio_lista,
        p.costo_estandar
    FROM raw.productos_origen p
    WHERE NOT EXISTS (
        SELECT 1 FROM dm_ventas.Dim_Producto dp WHERE dp.producto_id_origen = p.producto_id
    );

    -- 2.2 Carga de Dim_Sucursal: estandariza textos de sucursal, ciudad, region y canal
    INSERT INTO dm_ventas.Dim_Sucursal (
        sucursal_id_origen, nombre_sucursal, ciudad, region, canal
    )
    SELECT
        s.sucursal_id,
        UPPER(LTRIM(RTRIM(s.nombre_sucursal))),
        UPPER(LTRIM(RTRIM(s.ciudad))),
        UPPER(LTRIM(RTRIM(s.region))),
        UPPER(LTRIM(RTRIM(s.canal)))
    FROM raw.sucursales_origen s
    WHERE NOT EXISTS (
        SELECT 1 FROM dm_ventas.Dim_Sucursal ds WHERE ds.sucursal_id_origen = s.sucursal_id
    );

    -- 2.3 Carga de Dim_Cliente: limpia nulos en segmento asignando 'ESTANDAR' y deriva tipo_cliente
    INSERT INTO dm_ventas.Dim_Cliente (
        cliente_id_origen, nombre_cliente, segmento, tipo_cliente
    )
    SELECT
        c.cliente_id,
        LTRIM(RTRIM(c.nombre_cliente)),
        UPPER(COALESCE(NULLIF(LTRIM(RTRIM(c.segmento)), ''), 'ESTANDAR')),
        CASE
            WHEN UPPER(COALESCE(NULLIF(LTRIM(RTRIM(c.segmento)), ''), 'ESTANDAR')) IN ('CORPORATIVO', 'PYME')
                THEN 'B2B'
            ELSE 'B2C'
        END
    FROM raw.clientes_origen c
    WHERE NOT EXISTS (
        SELECT 1 FROM dm_ventas.Dim_Cliente dc WHERE dc.cliente_id_origen = c.cliente_id
    );

    -- 2.4 Carga de Dim_Tiempo a partir de fechas validas de transacciones entregadas
    ;WITH fechas_validas AS (
        SELECT DISTINCT fecha_venta
        FROM raw.ventas_origen
        WHERE estado_orden = 'ENTREGADO'
          AND producto_id IS NOT NULL
          AND precio_unitario IS NOT NULL
          AND cantidad > 0
    )
    INSERT INTO dm_ventas.Dim_Tiempo (
        tiempo_sk, fecha, anio, trimestre, mes, anio_mes, nombre_mes, es_fin_semana
    )
    SELECT
        (YEAR(f.fecha_venta) * 10000) + (MONTH(f.fecha_venta) * 100) + DAY(f.fecha_venta),
        f.fecha_venta,
        YEAR(f.fecha_venta),
        DATEPART(QUARTER, f.fecha_venta),
        MONTH(f.fecha_venta),
        CONVERT(CHAR(7), f.fecha_venta, 120),
        CASE MONTH(f.fecha_venta)
            WHEN 1  THEN 'Enero'      WHEN 2  THEN 'Febrero'
            WHEN 3  THEN 'Marzo'      WHEN 4  THEN 'Abril'
            WHEN 5  THEN 'Mayo'       WHEN 6  THEN 'Junio'
            WHEN 7  THEN 'Julio'      WHEN 8  THEN 'Agosto'
            WHEN 9  THEN 'Septiembre' WHEN 10 THEN 'Octubre'
            WHEN 11 THEN 'Noviembre'  WHEN 12 THEN 'Diciembre'
        END,
        CASE WHEN ((DATEDIFF(DAY, '1900-01-01', f.fecha_venta) % 7) + 1) IN (6, 7) THEN 1 ELSE 0 END
    FROM fechas_validas f
    WHERE NOT EXISTS (
        SELECT 1 FROM dm_ventas.Dim_Tiempo dt WHERE dt.fecha = f.fecha_venta
    );

    -- 2.5 Carga de Fact_Ventas: limpieza de registros invalidos, resolucion de FKs y calculo de Margen
    ;WITH ventas_limpias AS (
        SELECT
            v.orden_id,
            v.fecha_venta,
            v.producto_id,
            v.sucursal_id,
            v.cliente_id,
            v.cantidad,
            v.precio_unitario,
            v.costo_unitario,
            CAST(v.cantidad * v.precio_unitario AS DECIMAL(14,2)) AS ingresos_totales,
            CAST(v.cantidad * v.costo_unitario  AS DECIMAL(14,2)) AS costo_total
        FROM raw.ventas_origen v
        WHERE v.estado_orden = 'ENTREGADO'
          AND v.producto_id IS NOT NULL
          AND v.precio_unitario IS NOT NULL
          AND v.cantidad > 0
    )
    INSERT INTO dm_ventas.Fact_Ventas (
        tiempo_sk, producto_sk, sucursal_sk, cliente_sk, orden_id,
        cantidad, precio_unitario, costo_unitario,
        ingresos_totales, costo_total, margen_bruto, margen_pct
    )
    SELECT
        dt.tiempo_sk,
        dp.producto_sk,
        ds.sucursal_sk,
        dc.cliente_sk,
        vl.orden_id,
        vl.cantidad,
        vl.precio_unitario,
        vl.costo_unitario,
        vl.ingresos_totales,
        vl.costo_total,
        CAST(vl.ingresos_totales - vl.costo_total AS DECIMAL(14,2)),
        CAST(((vl.ingresos_totales - vl.costo_total) * 100.0) / NULLIF(vl.ingresos_totales, 0) AS DECIMAL(6,2))
    FROM ventas_limpias vl
    INNER JOIN dm_ventas.Dim_Tiempo   dt ON dt.fecha              = vl.fecha_venta
    INNER JOIN dm_ventas.Dim_Producto dp ON dp.producto_id_origen = vl.producto_id
    INNER JOIN dm_ventas.Dim_Sucursal ds ON ds.sucursal_id_origen = vl.sucursal_id
    INNER JOIN dm_ventas.Dim_Cliente  dc ON dc.cliente_id_origen  = vl.cliente_id
    WHERE NOT EXISTS (
        SELECT 1 FROM dm_ventas.Fact_Ventas fv WHERE fv.orden_id = vl.orden_id
    );

    SET @filas_nuevas = @@ROWCOUNT;

    -- 2.6 Reconciliacion del lote ETL
    SELECT @filas_leidas = COUNT(*) FROM raw.ventas_origen;
    SELECT @filas_validas = COUNT(*)
    FROM raw.ventas_origen
    WHERE estado_orden = 'ENTREGADO' AND producto_id IS NOT NULL AND precio_unitario IS NOT NULL AND cantidad > 0;
    SELECT @total_fact = COUNT(*) FROM dm_ventas.Fact_Ventas;
    SET @filas_descartadas = @filas_leidas - @filas_validas;

    SET @estado_ctrl = CASE
        WHEN @filas_leidas = (@total_fact + @filas_descartadas)
            THEN 'OK (Leidas = Cargadas + Descartadas)'
        ELSE 'DESCUADRE'
    END;

    INSERT INTO dm_ventas.etl_control_cargas (
        filas_leidas_raw, filas_descartadas, filas_validas,
        filas_nuevas_insertadas, total_actual_fact, estado_reconciliacion
    )
    VALUES (
        @filas_leidas, @filas_descartadas, @filas_validas,
        @filas_nuevas, @total_fact, @estado_ctrl
    );

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- Verificacion de reconciliacion y conteos del modelo estrella
SELECT * FROM dm_ventas.etl_control_cargas ORDER BY ejecucion_id DESC;
GO

-- ============================================================================
-- FASE 3: OPTIMIZACION Y VALIDACION DE RENDIMIENTO (ANTES VS. DESPUES)
-- ============================================================================
-- Nota tecnica de motor:
--   En PostgreSQL el rendimiento se evalua con EXPLAIN ANALYZE (Execution Time).
--   En SQL Server (SSMS), el equivalente directo es activar SET STATISTICS IO ON,
--   SET STATISTICS TIME ON y el Plan de ejecucion real (Ctrl + M).

-- ----------------------------------------------------------------------------
-- [PRUEBA A - ANTES DE OPTIMIZAR]
-- Consulta analitica directa sobre tablas crudas (sin indices ni capa semantica),
-- repitiendo limpieza, joins y calculos de margen en tiempo real.
-- Seleccionar este bloque con Ctrl + M activado y tomar Captura 1 (Mensajes + Plan).
-- ----------------------------------------------------------------------------
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    YEAR(v.fecha_venta)                                                       AS anio,
    MONTH(v.fecha_venta)                                                      AS mes,
    UPPER(COALESCE(NULLIF(LTRIM(RTRIM(p.categoria)), ''), 'SIN CATEGORIA'))   AS categoria,
    UPPER(LTRIM(RTRIM(s.region)))                                             AS region,
    COUNT(v.orden_id)                                                         AS total_ordenes,
    SUM(v.cantidad)                                                           AS unidades_vendidas,
    SUM(CAST(v.cantidad * v.precio_unitario AS DECIMAL(14,2)))                AS ingresos_totales,
    SUM(CAST(v.cantidad * (v.precio_unitario - v.costo_unitario) AS DECIMAL(14,2))) AS margen_bruto
FROM raw.ventas_origen v
INNER JOIN raw.productos_origen  p ON p.producto_id = v.producto_id
INNER JOIN raw.sucursales_origen s ON s.sucursal_id = v.sucursal_id
WHERE v.estado_orden = 'ENTREGADO'
  AND v.producto_id IS NOT NULL
  AND v.precio_unitario IS NOT NULL
  AND v.cantidad > 0
GROUP BY
    YEAR(v.fecha_venta),
    MONTH(v.fecha_venta),
    UPPER(COALESCE(NULLIF(LTRIM(RTRIM(p.categoria)), ''), 'SIN CATEGORIA')),
    UPPER(LTRIM(RTRIM(s.region)))
ORDER BY anio, mes, region, categoria;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

-- ----------------------------------------------------------------------------
-- APLICACION DE OPTIMIZACIONES: INDICES DE COBERTURA + VISTA INDEXADA (MATERIALIZADA)
-- ----------------------------------------------------------------------------
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Fact_Ventas_Tiempo_Cov' AND object_id = OBJECT_ID(N'dm_ventas.Fact_Ventas'))
BEGIN
    CREATE NONCLUSTERED INDEX IX_Fact_Ventas_Tiempo_Cov
    ON dm_ventas.Fact_Ventas (tiempo_sk, producto_sk, sucursal_sk, cliente_sk)
    INCLUDE (cantidad, ingresos_totales, costo_total, margen_bruto);
END;
GO

-- Opciones requeridas por SQL Server para materializar vistas indexadas
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO

DROP VIEW IF EXISTS dm_ventas.vw_resumen_ejecutivo_bi;
GO

-- Capa Semantica Materializada: pre-agrega los KPIs por mes, categoria, region y segmento
CREATE VIEW dm_ventas.vw_resumen_ejecutivo_bi
WITH SCHEMABINDING
AS
SELECT
    dt.anio,
    dt.mes,
    dt.anio_mes,
    dt.nombre_mes,
    dp.categoria,
    ds.nombre_sucursal,
    ds.region,
    ds.canal,
    dc.segmento,
    dc.tipo_cliente,
    COUNT_BIG(*)           AS total_ordenes,
    SUM(fv.cantidad)       AS unidades_vendidas,
    SUM(fv.ingresos_totales) AS ingresos_totales,
    SUM(fv.costo_total)    AS costo_total,
    SUM(fv.margen_bruto)   AS margen_bruto
FROM dm_ventas.Fact_Ventas fv
INNER JOIN dm_ventas.Dim_Tiempo   dt ON dt.tiempo_sk   = fv.tiempo_sk
INNER JOIN dm_ventas.Dim_Producto dp ON dp.producto_sk = fv.producto_sk
INNER JOIN dm_ventas.Dim_Sucursal ds ON ds.sucursal_sk = fv.sucursal_sk
INNER JOIN dm_ventas.Dim_Cliente  dc ON dc.cliente_sk  = fv.cliente_sk
GROUP BY
    dt.anio, dt.mes, dt.anio_mes, dt.nombre_mes,
    dp.categoria, ds.nombre_sucursal, ds.region, ds.canal,
    dc.segmento, dc.tipo_cliente;
GO

-- Materializa fisicamente la vista en disco mediante un indice agrupado unico
CREATE UNIQUE CLUSTERED INDEX IX_vw_resumen_ejecutivo_bi
ON dm_ventas.vw_resumen_ejecutivo_bi (anio, mes, region, nombre_sucursal, categoria, segmento);
GO

-- ----------------------------------------------------------------------------
-- [PRUEBA B - DESPUES DE OPTIMIZAR]
-- Misma consulta resuelta mediante la Capa Semantica Materializada (WITH NOEXPAND).
-- Seleccionar este bloque con Ctrl + M activado y tomar Captura 2 (Mensajes + Plan).
-- ----------------------------------------------------------------------------
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

SELECT
    anio,
    mes,
    categoria,
    region,
    SUM(total_ordenes)     AS total_ordenes,
    SUM(unidades_vendidas) AS unidades_vendidas,
    SUM(ingresos_totales)  AS ingresos_totales,
    SUM(margen_bruto)      AS margen_bruto
FROM dm_ventas.vw_resumen_ejecutivo_bi WITH (NOEXPAND)
GROUP BY anio, mes, categoria, region
ORDER BY anio, mes, region, categoria;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/*
   Equivalencia en PostgreSQL (referencia de sintaxis EXPLAIN ANALYZE):
   --------------------------------------------------------------------
   -- Antes:  EXPLAIN ANALYZE SELECT ... FROM raw.ventas_origen JOIN ... GROUP BY ...;
   -- Vista:  CREATE MATERIALIZED VIEW dm_ventas.mv_resumen_ejecutivo_bi AS SELECT ... WITH DATA;
   -- Despues: EXPLAIN ANALYZE SELECT ... FROM dm_ventas.mv_resumen_ejecutivo_bi GROUP BY ...;
*/

-- ============================================================================
-- FASE 4: CAPA DE VISUALIZACION Y VALIDACION DE LOS 4 KPIS ESTRATEGICOS
-- ============================================================================

-- Vista final lista para conectar desde Power BI Desktop / Tableau / Looker
CREATE OR ALTER VIEW dm_ventas.vw_bi_dashboard_ventas
AS
SELECT
    DATEFROMPARTS(anio, mes, 1) AS fecha_mes,
    anio,
    mes,
    anio_mes,
    nombre_mes,
    categoria,
    nombre_sucursal             AS sucursal,
    region,
    canal,
    segmento,
    tipo_cliente,
    total_ordenes,
    unidades_vendidas,
    ingresos_totales,
    costo_total,
    margen_bruto,
    CAST((margen_bruto * 100.0) / NULLIF(ingresos_totales, 0) AS DECIMAL(6,2)) AS margen_pct,
    CAST(ingresos_totales / NULLIF(total_ordenes, 0) AS DECIMAL(12,2))         AS ticket_promedio
FROM dm_ventas.vw_resumen_ejecutivo_bi WITH (NOEXPAND);
GO

-- 4.1 Validacion de los 4 KPIs Estrategicos Globales (Tarjetas del Dashboard)
SELECT
    SUM(ingresos_totales)                                                       AS kpi1_ingresos_totales,
    SUM(margen_bruto)                                                           AS kpi2_margen_bruto,
    CAST((SUM(margen_bruto) * 100.0) / NULLIF(SUM(ingresos_totales), 0) AS DECIMAL(6,2)) AS kpi3_margen_pct,
    CAST(SUM(ingresos_totales) / NULLIF(SUM(total_ordenes), 0) AS DECIMAL(12,2)) AS kpi4_ticket_promedio,
    SUM(total_ordenes)                                                          AS total_ordenes,
    SUM(unidades_vendidas)                                                      AS total_unidades
FROM dm_ventas.vw_bi_dashboard_ventas;

-- 4.2 Resumen Anual con Crecimiento YoY (CTE + LAG + NULLIF)
WITH resumen_anual AS (
    SELECT
        anio,
        SUM(total_ordenes)    AS total_ordenes,
        SUM(ingresos_totales) AS ingresos_totales,
        SUM(margen_bruto)     AS margen_bruto,
        CAST((SUM(margen_bruto) * 100.0) / NULLIF(SUM(ingresos_totales), 0) AS DECIMAL(6,2)) AS margen_pct
    FROM dm_ventas.vw_bi_dashboard_ventas
    GROUP BY anio
)
SELECT
    anio,
    total_ordenes,
    ingresos_totales,
    margen_bruto,
    margen_pct,
    CAST(
        ((ingresos_totales - LAG(ingresos_totales) OVER (ORDER BY anio)) * 100.0)
        / NULLIF(LAG(ingresos_totales) OVER (ORDER BY anio), 0)
        AS DECIMAL(6,2)
    ) AS crecimiento_ingresos_yoy_pct
FROM resumen_anual
ORDER BY anio;

-- 4.3 Rentabilidad por Categoria (soporte para grafico de barras y hallazgos)
SELECT
    categoria,
    SUM(ingresos_totales) AS ingresos_totales,
    SUM(margen_bruto)     AS margen_bruto,
    CAST((SUM(margen_bruto) * 100.0) / NULLIF(SUM(ingresos_totales), 0) AS DECIMAL(6,2)) AS margen_pct
FROM dm_ventas.vw_bi_dashboard_ventas
GROUP BY categoria
ORDER BY ingresos_totales DESC;

-- 4.4 Desempeno por Region y Canal
SELECT
    region,
    canal,
    SUM(total_ordenes)    AS total_ordenes,
    SUM(ingresos_totales) AS ingresos_totales,
    SUM(margen_bruto)     AS margen_bruto
FROM dm_ventas.vw_bi_dashboard_ventas
GROUP BY region, canal
ORDER BY ingresos_totales DESC;
GO
