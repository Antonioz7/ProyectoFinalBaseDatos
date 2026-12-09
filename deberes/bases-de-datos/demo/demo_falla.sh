#!/usr/bin/env bash
# Demo en vivo del Data Trust Gate: rompe un dato A PROPÓSITO dentro de una transacción, corre los 11 controles
# y muestra PREDICHO vs OBSERVADO. Cada escenario termina en ROLLBACK: no deja nada modificado.
# Uso:  bash demo/demo_falla.sh            (todos)      bash demo/demo_falla.sh 1   (solo el escenario 1)
cd "$(dirname "$0")/.."
C="${PG_CONTAINER:-logistpulse-final-postgres-1}"
PSQL="docker exec -i $C psql -U lp -d logistpulse -v ON_ERROR_STOP=1 -tA"

escenario() {  # $1=titulo  $2=predicho (controles que deben fallar)  $3=SQL que rompe el dato
  echo; echo "============================================================"
  echo "ESCENARIO: $1"
  echo "  ROMPEMOS:  $(echo "$3" | tr -s ' \n' ' ' | cut -c1-150)"
  echo "  PREDICHO:  $2"
  local salida
  salida=$({
    echo "BEGIN;"; echo "$3"
    for f in checks/dq_*.sql; do echo "\\echo ##$(basename "$f" .sql | cut -c1-5)"; cat "$f"; done
    echo "ROLLBACK;"
  } | $PSQL 2>&1 | grep -Ev '^(BEGIN|ROLLBACK|SET|UPDATE [0-9]+|INSERT 0 [0-9]+)$')
  local fallan; fallan=$(echo "$salida" | awk '/^##/{if(id&&n>0)printf "%s ",id; id=substr($0,3); n=0; next} NF{n++} END{if(id&&n>0)printf "%s",id}')
  echo "  OBSERVADO: fallan -> ${fallan:-(ninguno)}"
  echo "$salida" | awk '/^##/{id=substr($0,3); next} NF{print "      [" id "] " $0}' | head -6
}

sel="${1:-all}"
[ "$sel" = all ] || [ "$sel" = 1 ] && escenario "1. Stock inflado (escenario D de la cadena): alguien sube el saldo sin movimiento" \
  "DQ-08 (el saldo ya no es la suma de sus movimientos)" \
  "UPDATE inv.stock_level SET on_hand = on_hand + 50 WHERE sku_code = 'SKU-11';"

[ "$sel" = all ] || [ "$sel" = 2 ] && escenario "2. Pedido ingerido de un cliente que no está en el mapa maestro" \
  "DQ-07 (completitud/consistencia en la ingesta)" \
  "INSERT INTO ods.lab_order (code, lab_id, customer, dest_x, dest_y, status, created_at) VALUES ('PED-DEMO-1', 9001, 'Cliente Fantasma', 3, 4, 'NEW', now());"

[ "$sel" = all ] || [ "$sel" = 3 ] && escenario "3. Se rompe el mapeo de un cliente (nombre que no existe en master.customer)" \
  "DQ-01 (referencia huérfana) y DQ-04 (sin prioridad calculable)" \
  "UPDATE agent.lab_customer_map SET customer_name = 'Cliente 999' WHERE lab_customer = 'Ferretería La 10';"

[ "$sel" = all ] || [ "$sel" = 4 ] && escenario "4. Propuesta del agente olvidada: pendiente de aprobación hace 3 días" \
  "DQ-02 (actualidad). Las paradas coinciden, así que DQ-05 NO debe fallar" \
  "INSERT INTO agent.proposal (proposal_id, created_at, robot, order_codes, cost, budget, battery_before, algorithm, exact, source, status)
   VALUES ('P-DEMO-1', now() - interval '3 days', 'AMR-1', ARRAY['PED-A','PED-B'], 40, 80, 90, 'held-karp', true, 'rule', 'PENDING_APPROVAL');
   INSERT INTO agent.proposal_stop VALUES ('P-DEMO-1',1,'PED-A'),('P-DEMO-1',2,'PED-B');"

[ "$sel" = all ] || [ "$sel" = 5 ] && escenario "5. El mismo pedido asignado a dos propuestas vigentes (despacho duplicado)" \
  "DQ-06 (unicidad). Es la causa de un despacho fallido por duplicado" \
  "INSERT INTO agent.proposal (proposal_id, created_at, robot, order_codes, cost, budget, battery_before, algorithm, exact, source, status) VALUES
     ('P-DEMO-A', now(), 'AMR-1', ARRAY['PED-X'], 10, 80, 90, 'held-karp', true, 'rule', 'PENDING_APPROVAL'),
     ('P-DEMO-B', now(), 'AMR-2', ARRAY['PED-X'], 12, 80, 90, 'held-karp', true, 'rule', 'PENDING_APPROVAL');
   INSERT INTO agent.proposal_stop VALUES ('P-DEMO-A',1,'PED-X'),('P-DEMO-B',1,'PED-X');"

[ "$sel" = all ] || [ "$sel" = 6 ] && escenario "6. Compra marcada RECIBIDA sin su movimiento de ingreso al libro" \
  "DQ-09 (trazabilidad de la reposición)" \
  "INSERT INTO inv.purchase_order (sku_code, qty, status, proposed_by, approved_by, created_at, expected_at, received_at)
   VALUES ('SKU-05', 20, 'RECEIVED', 'agente', 'jefe.compras', now() - interval '2 days', now() - interval '1 day', now());"

if [ "$sel" = all ] || [ "$sel" = 7 ]; then
  echo; echo "============================================================"
  echo "ESCENARIO: 7. Privilegios: ¿puede el agente borrar su propia auditoría o falsear el inventario?"
  echo "  PREDICHO:  todos los intentos fallan (permission denied / trigger de solo inserción)"
  {
    echo "BEGIN; SET LOCAL ROLE lp_agent;"
    for s in "DELETE FROM agent.audit_event" "UPDATE agent.audit_event SET event_id = event_id" "UPDATE inv.stock_level SET on_hand=9999" "DELETE FROM inv.stock_movement"; do
      echo "DO \$\$ BEGIN EXECUTE '$s'; RAISE NOTICE 'PERMITIDO (MAL): $s'; EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'BLOQUEADO: $s'; END \$\$;"
    done
    echo "ROLLBACK;"
    echo "BEGIN; DO \$\$ BEGIN UPDATE inv.stock_movement SET qty = qty + 1 WHERE movement_id = (SELECT min(movement_id) FROM inv.stock_movement); RAISE NOTICE 'PERMITIDO (MAL): UPDATE como dueño'; EXCEPTION WHEN OTHERS THEN RAISE NOTICE 'BLOQUEADO incluso al dueño (trigger): %', SQLERRM; END \$\$; ROLLBACK;"
  } | docker exec -i "$C" psql -U lp -d logistpulse -v ON_ERROR_STOP=1 -tA 2>&1 | grep -E 'NOTICE|ERROR' | sed 's/^.*NOTICE:  /  OBSERVADO: /'
fi
echo; echo "(Todo se revirtió con ROLLBACK. Verifique con: bash scripts/db_check.sh)"
