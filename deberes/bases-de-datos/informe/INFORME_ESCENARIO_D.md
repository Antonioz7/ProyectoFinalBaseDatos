# Análisis estratégico · Bases de Datos · Escenario D «Cadena»
Equipo: individual · Integrante: Antonio Munoz · USFQ, Bases de Datos · Máx. 4 páginas

> Todo número lleva fuente (`make cadena`, `make autonomia`, `assumptions.json`, demo propia) o la etiqueta **SUPUESTO**. Ningún ahorro es real: el sistema usa datos sintéticos.

## 1. La decisión
**Pregunta (escenario D):** un saldo de inventario inflado hace que ~12 % de los pedidos no salgan completos. ¿Qué control se añade, quién es dueño y cuánto vale evitarlo?

**Decisión que se recomienda a la gerencia:** añadir **dos controles** al Data Trust Gate para la etapa de inventario/reposición —un *conteo cíclico contra el saldo* (DQ-12) y *SKU bajo mínimo sin compra abierta* (DQ-13)— y mantener al agente en **autonomía nivel 1**. El dueño del dato de stock es el **jefe de bodega**; el de las compras, el **jefe de compras**.

**Por qué importa la brecha.** DQ-08 (ya implementado) comprueba que `saldo = suma de movimientos`. Eso detecta una edición manual del saldo (demo: `SKU-11 · saldo 69 · movimientos 19`), pero **no detecta un dato falso y consistente**: si el movimiento y el saldo están ambos inflados (conteo mal hecho, merma no registrada, robo), DQ-08 dice OK mientras el pedido sale incompleto. Esa es exactamente la falla del escenario D y hoy nada del Gate la ve.

**Evidencia de que la etapa pesa** (`make cadena`, 20 días, escenario normal):

| Paso | Falta de producto | Fallidos totales | SLA a tiempo | Costo/día (USD) | Ahorro/mes |
|---|---|---|---|---|---|
| 0 · todo manual | 12,0 % | 31,0 % | 84,8 % | 166 | 0 |
| 1 · + reposición | 0,2 % | 25,2 % | 96,0 % | 156 | +214 |
| 2 · + packing | 0,2 % | 24,7 % | 96,3 % | 145 | +448 |
| 3 · + despacho | 0,2 % | 1,7 % | 99,7 % | 83 | +1.811 |

Lectura honesta: (a) la reposición reduce la falta de producto de 12 % a 0,2 % pero **sube** los fallidos de despacho (16,7 → 22,0 %), porque entran más pedidos al despacho manual; por eso se mira «fallidos totales». (b) El 12 % del modelo nace de un **supuesto** (comprador con sesgo de pronóstico −25 % y revisión cada 5 días), no de un saldo inflado: el simulador no tiene un parámetro de «saldo falso». Mi valoración del escenario D usa el 12 % como premisa del enunciado, no como resultado del modelo.

## 2. Alternativas
Criterios: (i) cubre el *saldo falso pero consistente*, (ii) costo mensual, (iii) tiempo de implantación, (iv) dependencia externa.

| Alternativa | Qué ganamos | Qué perdemos / riesgo | (i) | (ii) | (iii) | (iv) |
|---|---|---|---|---|---|---|
| **A. No hacer nada** (solo DQ-08) | Costo cero | Saldo falso consistente pasa; ~79 pedidos/mes incompletos (**SUPUESTO**: 12 % de 660) | No | 0 | 0 | No |
| **B. Controles DQ-12 + DQ-13 y conteo cíclico (recomendada)** | Detecta saldo falso contra el conteo físico y reposición olvidada; dueño claro | Trabajo humano de conteo; solo cubre los SKU contados | Sí | ≈ 25 USD/mes (**SUPUESTO**, abajo) | Días: son consultas + una tabla de conteos | No |
| **C. Comprar un WMS con inventario perpetuo (RFID/código de barras)** | Saldo casi en tiempo real; el conteo se vuelve ruido | Costo de licencia, hardware e integración **sin cotizar** (no se inventa cifra); costo de salida y datos fuera del lakehouse | Sí, mejor | A cotizar | Semanas a meses | Alta |
| **D. Forzar integridad en la BD** (CHECK/trigger que impida mover el saldo sin movimiento) | Previene en lugar de detectar | No ve el error de mundo real (el saldo coincide con el libro, no con el estante); aplicable solo a la edición manual | Parcial | Bajo | Días | No |

**Elegida: B**, con D como refuerzo barato. La A es dominada si el 12 % es real; la C solo se justifica cuando B revele diferencias grandes y persistentes (se decide con el dato de 30 días, §5).

## 3. Costos, beneficios y supuestos
**Valor de evitarlo** (aritmética reproducible; parámetros de `assumptions.json`):
- Pedidos/mes = 30/día × 22 días = **660** · incompletos al 12 % = **79,2**.
- Costo por pedido incompleto = `stockout_cost_per_order_usd` **8,0** (+ `rework_cost_per_failed_order_usd` 6,0 + `late_penalty_per_order_usd` 4,0).
- Bruto/mes: solo quiebre **634 USD** · quiebre + retrabajo **1.109 USD** · con penalidad de SLA **1.426 USD**.
- El control no evita todo: con detección y corrección de **50 % / 80 % / 100 %** (**SUPUESTO**), el evitado (solo quiebre) es **317 / 507 / 634 USD/mes**.

**Costo del control (SUPUESTO):** conteo cíclico de 15 min/día × 22 días × `packer_hourly_usd` 4,5 = **≈ 25 USD/mes**; las consultas DQ no tienen costo apreciable.

**Beneficio neto estimado:** ≈ **290–610 USD/mes** (rango 317–634 menos 25), equivalente a ~16–34 % del ahorro total de la cadena (1.811 USD/mes). Es pequeño en USD absolutos: el argumento fuerte no es el dinero sino que el control cierra la única brecha que deja pasar **datos falsos pero consistentes**.

**Qué dato real invertiría la conclusión:** (1) la tasa real de pedidos incompletos por causa (¿es saldo falso o pronóstico?); si el saldo falso explica < 2 % de los 12 %, el valor cae por debajo del costo de conteo y gana la alternativa A; (2) el costo real de un pedido incompleto (DANEC; `docs/SOLICITUD_DATOS_DANEC.md`, filas 5 y 7); (3) la discrepancia real conteo-vs-saldo por SKU.

## 4. Riesgos, gobernanza y límites
**Controles propuestos (especificación; DQ-12 y DQ-13 no están en el repositorio):**

| Control | Etapa | Dimensión | Regla de negocio | Umbral | Dueño | Acción del agente al fallar | Costo de no tenerlo |
|---|---|---|---|---|---|---|---|
| **DQ-12 Conteo vs saldo** | Inventario | Exactitud (validez frente al mundo real) | El saldo de cada SKU contado esta semana coincide con el conteo físico | Diferencia > 2 % o > 1 unidad en SKU de alta rotación (**SUPUESTO**) | Jefe de bodega | **Detener** reservas y reposición automática de ese SKU hasta reconciliar | 317–634 USD/mes (§3) |
| **DQ-13 Bajo mínimo sin compra** | Reposición | Completitud / oportunidad | Todo SKU con disponible < mínimo tiene una compra abierta | 0 SKU en esa condición > 24 h (**SUPUESTO**) | Jefe de compras | **Avisar** y proponer la compra (la aprueba una persona) | Quiebre de stock; 8 USD por pedido afectado |

*DQ-13 se probó contra la base real:* sin falla devuelve 0 filas; al forzar `reserved = on_hand` en SKU-11 en una transacción, devuelve `SKU-11 · disponible 0 · mínimo 8`. Consulta: `SELECT sku_code, available, min_stock FROM mart_ops.v_stock_coverage WHERE below_min AND on_order = 0;`. DQ-12 requiere una tabla de conteos que **no existe**; no se implementó ni probó.

| Riesgo | Prob./impacto | Dueño | Control existente | Qué NO se verificó |
|---|---|---|---|---|
| Saldo editado sin movimiento | Media / alto | Jefe de bodega | **DQ-08** (probado en demo) + trigger de solo inserción en `stock_movement` | Que el rol `lp` (dueño) pueda saltarse la auditoría: no hay trigger en `agent.audit_event` |
| Saldo falso pero consistente | Media / alto | Jefe de bodega | Ninguno hoy → DQ-12 | Su frecuencia real |
| Cliente sin mapear (15 % del escenario A) | Alta / medio | Datos maestros | DQ-01, DQ-04, DQ-07 (probados) | Si el SLA de corrección se cumple |
| Controles que pasan en vacío | Alta / medio | Yo (analista) | — | **7 de 11 controles tenían 0 filas** y daban OK sin probar nada; solo la demo con falla provocada los ejercita |
| Datos personales en auditoría | Baja / alto | Dueño de datos | `payload jsonb` completo, sin enmascarar | Política de retención (no definida en el repositorio) |

**Qué cubre y qué NO cubre el Gate:** detecta *a posteriori* inconsistencias internas del dato; no verifica exactitud contra el mundo real (de ahí DQ-12), no gobierna contratos de eventos (`schemaVersion`, deduplicación por `eventId`: el consumidor no existe) ni privacidad. **Auditoría de solo inserción:** `lp_agent` solo tiene `INSERT`; la demo mostró 4/4 intentos de `lp_agent` bloqueados y, además, el trigger de `stock_movement` bloqueó al propio dueño. No basta para un auditor externo: falta cadena de hash y que el dueño del esquema también quede bloqueado.

**No verificado por el docente ni por mí:** el código Java del laboratorio y los workflows de GitHub Actions; el adaptador de LLM contra la API real. Del material entregado corregí un error de orden de roles (`lp_reader`), reemplacé las imágenes de MinIO (ya no existen) y documenté que `13_privilege_tests.sql` corre antes de crear las tablas `inv.*` (ver `ETAPAS_1_A_4.md`).

## 5. Recomendación y conexión con el Deber 3
**Autonomía recomendada: nivel 1** (una persona aprueba cada propuesta). Evidencia de `make autonomia` (escenario normal):

| Caso | Fallidos | SLA corporativo | Aprobaciones/día | Sin aprobar | Horas-persona/día | Ahorro/mes |
|---|---|---|---|---|---|---|
| Nivel 1 | 0,33 % | 98,6 % | 13,6 | 0 % | 1,13 | +1.032 |
| Nivel 2 | 0,50 % | 98,6 % | 7,7 | 43 % | 0,84 | +1.078 |

El nivel 2 ahorra **46 USD/mes (+4,5 %)** y 0,29 h-persona/día, pero sube los fallidos (+0,17 pp) y en *flota reducida* baja el SLA corporativo de 91,5 % a 89,4 %. Ganancia pequeña, riesgo asimétrico: errores raros pero graves no están modelados. Además, con el Gate actual un 43 % de viajes sin revisión humana dependería de controles que hoy pasan en vacío o no existen (DQ-12).

**Condiciones para subir a nivel 2 (propuestas, a validar):** durante 30 días consecutivos (i) ≥ 95 % de propuestas aprobadas **sin corrección** (el simulador asume que la persona detecta el 50 % de los errores, **SUPUESTO**; hay que medirlo); (ii) DQ-01…DQ-13 en OK con **datos reales presentes** (no en vacío); (iii) fallidos ≤ los de nivel 1 + 0,1 pp. **Regreso automático a nivel 1** si en cualquier semana la tasa de corrección supera 10 % o un control crítico (DQ-06, DQ-08, DQ-12) falla.

**Conexión con el Deber 3:** *[completar con tu revisión de literatura: qué nivel de autonomía recomendaste allí, qué fuentes (WEF) citaste, qué se mantuvo y qué cambió. No lo redacté porque no tengo ese documento y no debo inventar fuentes ni cifras.]* Hallazgo de este sistema para contrastar: la autonomía no está limitada por el modelo sino por la **calidad verificable del dato**; antes de subir de nivel hay que probar que los controles detectan fallas reales.

**Próximo paso medible (30 días):** implementar la tabla de conteos y DQ-12/DQ-13; medir la discrepancia conteo-vs-saldo por SKU y la tasa de corrección humana; con esas dos cifras decidir B vs C (WMS) y nivel 1 vs 2.

## Evidencia de la demostración
Comando: `bash deberes/bases-de-datos/demo/demo_falla.sh`. Predicho vs observado (7 escenarios, todos coinciden): stock inflado → DQ-08 (`SKU-11|69|19`); cliente fantasma → DQ-07; mapa roto → DQ-01 y DQ-04; propuesta de 3 días → solo DQ-02; pedido duplicado → DQ-06; compra recibida sin ingreso → DQ-09; privilegios → 4/4 intentos de `lp_agent` bloqueados + trigger frente al dueño. Cada escenario termina en `ROLLBACK`; después, `db_check` 11/11 OK.

## Declaración de uso de IA
*(Borrador a confirmar por el integrante antes de entregar.)* Usamos Claude (Anthropic) para leer los materiales del proyecto, ejecutar los comandos, corregir errores de ejecución, escribir el script de demostración y redactar el borrador de este informe. Verificamos a mano mediante la ejecución real contra Postgres: los 11 controles, la prueba de privilegios, los 14 tests, la demo con predicción y las cifras de `make cadena` y `make autonomia` (las de cadena coinciden con la tabla del enunciado). No verificamos: el código Java, los workflows de CI, el adaptador de LLM, la frecuencia real de saldo falso, ni ninguna cifra de ahorro fuera del simulador; DQ-12 está especificado pero no implementado. Cada integrante puede explicar y defender lo entregado.
