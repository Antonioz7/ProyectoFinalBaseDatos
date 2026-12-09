# Etapas 1 a 4 · Antonio Munoz · Bases de Datos (LOGISTPULSE)

Evidencia de ejecución real (Docker, Postgres 16) el 9-dic-2026. Todo lo de este documento se corrió; lo que no, está marcado.

## Etapa 1 · Sistema funcionando
| Paso | Resultado |
|---|---|
| Servicios (solo lakehouse: Postgres, S3, Grafana) | arriba y *healthy* |
| Seed + ETL + ML | 4.000 pedidos · 3.869 envíos en `dw.fact_shipment` · modelo HGB (AUC 0,675, atraso 15,3 %) |
| Esquema del deber (`sql/10–15`) | aplicado; idempotente (segunda pasada sin errores) |
| Data Trust Gate | **11/11 OK** |
| `make test-bd` (pytest) | **14 pruebas pasan** (el enunciado dice 11) |
| Prueba de privilegios (`13_privilege_tests.sql`) | pasa: `lp_agent` recibe `insufficient_privilege` en 7 intentos |

### Hallazgos sobre el material entregado (reportar al docente / declarar como «no verificado por el docente»)
1. **`04_agent.sql` usa `lp_reader` antes de crearlo** (se crea en `99_grants.sql`). En una base nueva Postgres no arranca. *Corrección aplicada:* creación idempotente del rol en ambos archivos.
2. **`13_privilege_tests.sql` corre antes que `14_inventory_chain.sql`** y prueba tablas `inv.*` que aún no existen: `db-apply` falla la primera vez y pasa la segunda. No se modificó (el nombre lo citan el enunciado y las pruebas).
3. **Las imágenes de MinIO ya no existen en Docker Hub ni quay.io**: `make up`/`lakehouse-data` no funcionan tal cual. *Solución:* `docker-compose.s3mock.yml` (override con `adobe/s3mock`, API S3 compatible).
4. **`make db-apply` / `db-check` no funcionan como están**: usan `psql -f sql/...` dentro del contenedor, donde esos archivos no están montados; y en Windows `make` usa `cmd`, que no entiende `VAR=valor cmd`. Se ejecutaron los mismos scripts pasando cada archivo por stdin.
5. **7 de los 11 controles pasan «en vacío»**: `agent.proposal`, `audit_event`, `lab_order`, `purchase_order` y `packing_*` tienen 0 filas. «11/11 OK» solo prueba que el SQL corre, no que el dato sea bueno. Por eso la demo siembra la falla.

## Etapa 2 · El modelo (guion de 2 min)
- **1FN.** `agent.proposal.order_codes text[]` guarda varios valores en una celda: no se puede unir, indexar ni garantizar unicidad por pedido. `agent.proposal_stop (proposal_id, stop_seq)` con PK compuesta y FK a la propuesta lo resuelve: una fila por parada, `stop_seq` conserva el orden de la ruta y `proposal_stop_code_idx` permite buscar por pedido. Lo que se gana, medible: **DQ-06** (un pedido en dos propuestas vigentes) solo es expresable con la tabla.
- **Por qué no hay FK a `master.customer`.** `lp.seed` hace `TRUNCATE` de `master.customer`, y una FK lo impediría (comentario de `04_agent.sql`). Costo: la base ya no impide un cliente huérfano. Compensación: `lab_customer_map` (conformación de maestros) + **DQ-01** (mapa → master), **DQ-04** (prioridad calculable) y **DQ-07** (pedido → mapa). Es integridad *detectada*, no *impedida*.
- **Auditoría de solo inserción.** `lp_agent` tiene `INSERT` en `audit_event` y nada más; en `proposal` solo `UPDATE (status, decided_by)`. Observado en la demo: `DELETE` y `UPDATE` sobre la auditoría y el inventario → bloqueados. En `inv.stock_movement` además un **trigger** bloquea `UPDATE/DELETE` *incluso al dueño*: un error se compensa con otro movimiento.
- **Límite honesto:** el superusuario `lp` sí puede alterar `audit_event` (no hay trigger ahí, a diferencia del libro de inventario) y no hay cadena de hash. Para un auditor externo no basta.
- **Invariantes en CHECK:** `cost <= budget`; `PENDING_APPROVAL ⇔ decided_by IS NULL`; compra APPROVED/RECEIVED exige aprobador; `reserved <= on_hand`.

## Etapa 3 · Data Trust Gate: 5 dimensiones → controles
| Dimensión | Controles | Etapa | Brecha |
|---|---|---|---|
| Completitud | DQ-04, DQ-07 | Pedidos | prioridad vacía solo se ve si el cliente está en el mapa |
| Validez | DQ-05, DQ-10 | Despacho, Packing | no hay validez de **valores** de negocio (ej. qty absurda en una compra) |
| Unicidad | DQ-06 (+ PK de `lab_order`, `packing_job.order_code UNIQUE`) | Pedidos | sin deduplicación por `eventId` de eventos (el consumidor no existe) |
| Consistencia | DQ-01, DQ-03, DQ-08 | Pedidos, Despacho, Inventario | un dato **falso pero consistente** (saldo y movimiento ambos inflados) pasa |
| Actualidad | DQ-02, DQ-11 | Despacho, Inventario | DQ-11 solo mira SKU con compra abierta; un SKU sin compra y sin movimientos no alerta |
| Trazabilidad | DQ-09 | Reposición | no valida *quién* aprobó, solo que exista el ingreso |

**Qué NO cubre el gate:** exactitud frente al mundo real (conteo físico), privacidad de clientes (la auditoría guarda `payload jsonb` completo), contratos de eventos (`schemaVersion`), ni desempeño. Es detección *a posteriori*, no prevención.

**Política del agente ante una falla (propuesta a defender):**
| Control que falla | Acción | Razón / costo |
|---|---|---|
| DQ-01, DQ-04 (cliente sin prioridad) | **Degradar**: prioridad mínima (1) + aviso al dueño de maestros | Detenerse frena a todos los clientes por uno; degradar puede retrasar un cliente corporativo: costo = penalidad de SLA |
| DQ-06, DQ-05 (duplicado/inválido) | **Detener** esa propuesta | Un duplicado produce un despacho fallido seguro |
| DQ-08 (stock ≠ libro) | **Detener** reposición y reservas del SKU | Es el escenario D: stock inflado → ~12 % de pedidos incompletos |
| DQ-02, DQ-11 (actualidad) | **Avisar** | El dato está viejo pero no es incorrecto |

## Etapa 4 · Demo en vivo (4 min)
Comando: `bash deberes/bases-de-datos/demo/demo_falla.sh` (cada escenario hace `ROLLBACK`; también `... demo_falla.sh 1` para uno solo).

| # | Se rompe | Predicho | Observado |
|---|---|---|---|
| 1 | `UPDATE inv.stock_level SET on_hand = on_hand + 50` (SKU-11) | DQ-08 | **DQ-08** · `SKU-11 · saldo 69 · movimientos 19` |
| 2 | Pedido de «Cliente Fantasma» en `ods.lab_order` | DQ-07 | **DQ-07** |
| 3 | Mapa de «Ferretería La 10» → «Cliente 999» | DQ-01 y DQ-04 | **DQ-01 y DQ-04** |
| 4 | Propuesta pendiente hace 3 días | DQ-02 (y DQ-05 no) | **solo DQ-02** |
| 5 | Mismo pedido en dos propuestas vigentes | DQ-06 | **DQ-06** |
| 6 | Compra RECIBIDA sin ingreso al libro | DQ-09 | **DQ-09** |
| 7 | `lp_agent` intenta borrar auditoría y alterar inventario | todo bloqueado | **4/4 intentos de `lp_agent` bloqueados**; además el trigger bloquea al propio dueño de `stock_movement` |

Tras la demo: tablas vacías de nuevo y `db_check` 11/11 OK (verificado).

## Cómo volver a levantar todo
```bash
docker compose -f docker-compose.yml -f docker-compose.s3mock.yml up -d postgres minio minio-init grafana
docker compose -f docker-compose.yml -f docker-compose.s3mock.yml run --rm seed   # luego: etl, ml
# esquema y controles: ver sección «Hallazgos» punto 4 (pasar cada .sql por stdin a psql)
```
