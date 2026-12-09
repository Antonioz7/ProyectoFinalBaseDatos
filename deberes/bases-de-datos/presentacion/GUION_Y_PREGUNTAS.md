# Etapa 7 · Guion, demo y preguntas · Antonio Munoz

Archivos: `LOGISTPULSE_Bases_de_Datos_Antonio_Munoz.pptx` (8 diapositivas, con notas del orador) y este guion.

## 1. Cronómetro (12:00 exactos)
| Tiempo | Diapositiva | Bloque (rúbrica) | Qué debe quedar dicho |
|---|---|---|---|
| 0:00–0:20 | 1 Portada | Apertura | El agente solo es tan confiable como su dato; 5 etapas, 11 controles |
| 0:20–1:20 | 2 Primera forma normal | Modelo (2 min) | `order_codes[]` → `proposal_stop`; lo que se gana es DQ-06 |
| 1:20–2:00 | 3 Sin FK + auditoría | Modelo | Por qué no hay FK y cómo se compensa; auditoría de solo inserción y su límite |
| 2:00–3:30 | 4 Cinco dimensiones | Confianza (3 min) | Dimensión → control → brecha |
| 3:30–5:00 | 5 En vacío + política | Confianza | 7/11 en vacío; qué NO cubre el Gate; detener / degradar / avisar |
| 5:00–9:00 | 6 Demo | Demo (4 min) | Predecir, romper, observar, privilegios |
| 9:00–10:30 | 7 Escenario D | Estrategia (3 min) | Saldo falso consistente; DQ-12 y DQ-13; valor con supuestos |
| 10:30–12:00 | 8 Recomendación | Estrategia | Nivel 1, condiciones para subir, mensaje final |

**Regla de oro:** si vas con retraso, recorta la demo (escenarios 1, 3, 4 y 7), nunca el cierre. Ensaya dos veces con cronómetro; la demo es lo que más se desvía.

**Pendiente tuyo (rúbrica «Conexión con el Deber 3», 3 pts):** en la diapositiva 8 di en una frase qué recomendaste en el Deber 3, qué se mantuvo y qué cambió. No lo escribí porque no tengo ese documento. Hay un recordatorio en las notas de esa diapositiva.

## 2. Preparación de la demo (hacer 15 min antes)
```powershell
# 1. Docker Desktop abierto y en "Engine running"
cd "C:\Users\nikol\Desktop\SEPTIMO\Base de Datos\Proyecto\logistpulse-proyecto-final"
docker compose -f docker-compose.yml -f docker-compose.s3mock.yml up -d postgres minio minio-init grafana
docker compose ps        # postgres debe decir (healthy)
```
```bash
# 2. En Git Bash, desde deberes/bases-de-datos: línea base limpia
for f in checks/dq_*.sql; do out=$(docker exec -i logistpulse-final-postgres-1 psql -U lp -d logistpulse -tA < "$f"); [ -n "$out" ] && echo "FALLA $f" || echo "OK $f"; done
# 3. La demo
bash demo/demo_falla.sh        # todos (≈ 20 s)   ·   bash demo/demo_falla.sh 1   # solo uno
```
- Si la base se recreó (`down -v`), hay que repetir seed/etl/ml y la aplicación del esquema (ver `informe/ETAPAS_1_A_4.md`, «Cómo volver a levantar todo»).
- **Plan B sin Docker:** la tabla de la diapositiva 6 + capturas de la ejecución + `python -m pytest` en `deberes/bases-de-datos` (14 pruebas, no usan Docker). Toma las capturas hoy.
- **Frase para abrir la demo:** «Voy a decir antes qué control debe fallar. Si me equivoco, lo verán.»

## 3. Banco de preguntas y respuestas con evidencia
Formato: **respuesta corta** → *qué evidencia tienes* → *qué NO sabes*.

**¿Por qué `order_codes[]` viola la 1FN y qué se gana?**
Guarda varios valores en una celda. Con `proposal_stop` (PK `proposal_id, stop_seq`) se une, se indexa y se controla unicidad. Evidencia: DQ-06 solo existe gracias a esa tabla; demo escenario 5.

**¿Por qué no hay FK a `master.customer` y cómo se compensa?**
`lp.seed` hace `TRUNCATE` de esa tabla; una FK lo impediría (comentario en `04_agent.sql`). Se compensa detectando: DQ-01, DQ-04, DQ-07. Costo: integridad detectada, no impedida. Evidencia: demo escenarios 2 y 3.

**¿Por qué la auditoría es de solo inserción y quién la lee? ¿Basta para un auditor externo?**
`lp_agent` solo tiene `INSERT`; lee `lp_reader`. No basta: el dueño del esquema (`lp`) sí podría modificarla (no hay trigger en `audit_event`, a diferencia de `stock_movement`) y no hay cadena de hash. Evidencia: demo escenario 7 y `13_privilege_tests.sql`.

**¿Por qué el agente no puede borrar la auditoría?**
Porque el rol no tiene `DELETE` ni `UPDATE` sobre esa tabla; la base responde `insufficient_privilege`. Evidencia: en la demo, 4 de 4 intentos de `lp_agent` bloqueados (más el trigger, que bloquea incluso al dueño de `stock_movement`).

**`INSERT … ON CONFLICT (code) DO UPDATE`: ¿qué garantiza y qué no?**
Garantiza idempotencia por clave natural: reingerir el mismo pedido no lo duplica. No garantiza: que un pedido borrado en el lab desaparezca del lakehouse (no propaga borrados), ni detectar un cambio de código. *No lo probé contra el lab vivo (no lo levanté).*

**Si DQ-04 falla (cliente sin prioridad): ¿detener, degradar o avisar?**
Degradar: prioridad mínima (1) y aviso al dueño de datos maestros. Detener frena a todos los clientes por uno. Costo de degradar: un cliente corporativo puede perder SLA (penalidad 4 USD por pedido tardío en `assumptions.json`). Es una política que propongo, no algo que el sistema ya haga.

**¿Qué índice acelera `mart_agent.kpis` y cuándo una vista materializada?**
La vista agrupa por `date_trunc('day', created_at)`; hoy existe `proposal_status_idx (status, created_at)`. Un índice por `created_at` y una vista materializada convendrían con muchas propuestas. *No lo medí: lo comprobaría con `EXPLAIN ANALYZE` antes y después.*

**¿Qué KPI mostrarías a la gerencia? ¿Por qué la tasa de aceptación sola engaña?**
Despachos fallidos, SLA y horas-persona frente a la línea base manual. La aceptación sola engaña porque una persona que aprueba sin leer la infla: hay que acompañarla del % de *fallback* y el uso del presupuesto de batería (ya están en `mart_agent.kpis`) y de la tasa de corrección humana (esa **no** está en el mart: habría que añadirla).

**¿Qué datos personales hay en la auditoría y cuánto tiempo conservarlos?**
`audit_event.payload` guarda el JSON completo de la propuesta. *No verifiqué si incluye nombres de clientes ni hay política de retención definida en el repositorio.* Lo resolvería con una política escrita (plazo, enmascarado) acordada con el dueño del dato.

**¿Qué cubre y qué NO cubre el Data Trust Gate?**
Cubre inconsistencias internas, duplicados, actualidad y validez de reglas. No cubre exactitud frente al mundo real, privacidad, contratos de eventos ni prevención (detecta a posteriori). Evidencia: 7 de 11 controles daban OK con tablas vacías.

**¿Por qué «11 de 11 OK» no es suficiente?**
Porque 7 controles consultaban tablas con 0 filas. Solo la falla provocada demuestra que detectan algo.

**Un evento llega dos veces (entrega al-menos-una-vez): ¿qué KPI se distorsiona y dónde se deduplica?**
Despachos y SLA se cuentan doble. Se deduplicaría por `eventId` en el consumidor. *Hoy ese consumidor no existe: es contrato, no código.*

**¿Qué parte del ahorro simulado nace del modelo y cuál de un supuesto?**
Casi todo el salto del paso 3 (de 24,7 % a 1,7 % de fallidos) depende de que el despacho manual subestime la batería. En «manual sin errores» el paso 3 incluso empeora los fallidos (1,2 % → 1,7 %). Lo confirmaría con datos reales de DANEC (`docs/SOLICITUD_DATOS_DANEC.md`, filas 5 y 7).

**¿Qué pasaría con nivel 2 en vez de nivel 1?**
Ahorra 46 USD/mes (+4,5 %) pero sube los fallidos 0,17 pp y en flota reducida baja el SLA corporativo de 91,5 % a 89,4 %. Faltan controles (DQ-12) y medir la tasa real de corrección.

**¿Quién responde si una propuesta aprobada causa un daño? ¿Qué registro lo demuestra?**
La persona que aprobó (`decided_by`); queda en `agent.proposal` y en la auditoría. Límite: la auditoría puede ser alterada por el dueño del esquema.

**¿Qué pasa si el modelo de lenguaje se cae o alucina códigos?**
El validador determinista rechaza lo inviable y se usa el planificador de respaldo (README raíz). *No lo probé: el adaptador de LLM no está verificado contra la API real y yo no corrí el agente.*

**Suban la flota 10×: ¿qué se rompe primero?**
*No lo medí.* Lo verificaría subiendo `robots` y `orders_per_day` en `assumptions.json` y corriendo `make decision-lab`, mirando fallidos y horas de aprobación.

**¿Qué evidencia tienes de que funciona y cuál de que NO lo comprobaste?**
Funciona: 11 controles, 14 pruebas, prueba de privilegios y demo con predicción, todo contra Postgres real. No comprobado: código Java del lab, workflows de CI, adaptador LLM, cifras reales de ahorro, y DQ-12 (solo especificado).

**¿Qué cambios tuviste que hacer al material entregado?** (probable si preguntan por la ejecución)
Corregí el orden de creación del rol `lp_reader`; sustituí MinIO (sus imágenes ya no existen) por un S3 compatible; documenté que `13_privilege_tests.sql` corre antes de crear `inv.*` y que `make db-apply` no funciona tal cual. Detalle en `informe/ETAPAS_1_A_4.md`.

**¿Por qué dos controles nuevos si ya hay DQ-08 a DQ-11?**
Porque DQ-08 no ve un saldo falso pero consistente (DQ-12 lo cubre con conteo físico) y nada avisa de un SKU bajo mínimo sin compra abierta (DQ-13). *El enunciado dice que esas etapas no tienen control; el repositorio ya trae DQ-08 a DQ-11. Aclaro esa diferencia si me preguntan.*

**Si no sabes la respuesta:** «No lo sé; lo verificaría así: …» (da el comando o la consulta concreta). La rúbrica premia eso sobre inventar.

## 4. Sustentación individual (5 min): lo que debes poder decir sin leer
1. Los 4 hallazgos del material (rol `lp_reader`, MinIO, orden del script 13, `make db-apply`).
2. Las 5 dimensiones con su control y su brecha.
3. La cifra clave: **7 de 11 controles en vacío**, y por qué importa.
4. Predecir un escenario de la demo sin mirar: stock inflado → DQ-08 (`69 vs 19`); mapa roto → DQ-01 **y** DQ-04; propuesta vieja → **solo** DQ-02.
5. Las cuentas de D: 30 × 22 = 660 pedidos; 12 % = 79,2; × 8 USD = 634 USD/mes; el conteo ≈ 25 USD/mes. Todo supuesto.
6. Por qué nivel 1 y cuándo subirías a 2.
7. Qué no verificaste (lista de la pregunta «¿qué evidencia tienes?»).

## 5. Entrega final: checklist
- [ ] Completar la sección «Conexión con el Deber 3» del informe y la frase en la diapositiva 8.
- [ ] Confirmar la declaración de uso de IA (es un borrador).
- [ ] Pasar `informe/INFORME_ESCENARIO_D.md` a Word/PDF y comprobar que cabe en 4 páginas (≈ 2.000 palabras con tablas: puede pasarse; si es así, recorta §2 y §4).
- [ ] Capturas del plan B.
- [ ] Ensayar dos veces con cronómetro.
- [ ] Preguntar al docente por la diferencia 7 vs 11 controles y por el trabajo individual.
