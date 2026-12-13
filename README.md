# Data Mart de Ventas, Flujo ETL y Dashboard Ejecutivo (NovaTech Retail)

Proyecto final de consultoría de datos desarrollado en **SQL Server (T-SQL)**. Transforma 100,000 registros transaccionales crudos (2024–2025) en un **Esquema Estrella** optimizado para consumo en BI.

## Arquitectura del Proyecto
- **Fase 1 (Modelado Estrella):** `dm_ventas.Fact_Ventas` conectada por llaves foráneas a 4 dimensiones desnormalizadas (`Dim_Tiempo`, `Dim_Producto`, `Dim_Sucursal`, `Dim_Cliente`) con restricciones `PK`, `FK`, `UNIQUE` y `CHECK`.
- **Fase 2 (ETL):** Limpieza de 3,700 registros inválidos (órdenes canceladas, nulos y cantidades en cero), estandarización de textos, cálculo de `margen_bruto` y `margen_pct`, reconciliación (`100,000 = 96,300 + 3,700`) e idempotencia (`0` duplicados al re-ejecutar).
- **Fase 3 (Optimización):** Índice no agrupado de cobertura y Vista Indexada/Materializada (`dm_ventas.vw_resumen_ejecutivo_bi WITH SCHEMABINDING`), validando la reducción de lecturas lógicas y tiempo de ejecución antes vs. después.
- **Fase 4 (BI):** Vista ejecutiva `dm_ventas.vw_bi_dashboard_ventas` conectada al Dashboard con 4 KPIs estratégicos (`Ingresos Totales: $55.75M`, `Margen Bruto: $20.03M`, `Rentabilidad: 35.93%`, `Ticket Promedio: $578.92`).

## Cómo ejecutar
1. Abrir `Gonzalez_Angel_ProyectoFinal_DataMart_ETL.sql` en SQL Server Management Studio (SSMS).
2. Ejecutar con `F5` (crea automáticamente `DWH_NovaTech_PF`).
3. Activar `Ctrl + M` y ejecutar las Pruebas A y B para validar la mejora de rendimiento.
