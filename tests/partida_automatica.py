#!/usr/bin/env python3
"""
Prueba de que el juego RPG Bases tiene un final alcanzable: un bot juega una
partida completa usando SOLO los procedimientos de la base (los mismos que la app),
y tambien verifica que las reglas rechazan lo que deben rechazar.

Uso (desde la carpeta del proyecto):  python tests/partida_automatica.py
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import rpg_bases as m

# camino por el mapa (id de sala): 1 -> 2 -> 3 -> 5 -> 8 -> 11 -> 13 -> 14 -> 15
RUTA = [1, 2, 3, 5, 8, 11, 13, 14, 15]
fallos = []


def chequear(nombre, condicion):
    print(("  OK   " if condicion else "  FALLA") + " " + nombre)
    if not condicion:
        fallos.append(nombre)


def cargar(conn, pid):
    return m.consultar(conn, "SELECT * FROM v_estado_personaje WHERE id_personaje=%s", (pid,))[0]


def curarse(conn, pid, umbral=0.75):
    while True:
        e = cargar(conn, pid)
        if e["vida_actual"] >= umbral * e["vida_maxima"]:
            return
        pociones = m.consultar(conn, """SELECT i.id_item FROM Inventario inv JOIN Item i
              ON i.id_item=inv.id_item WHERE inv.id_personaje=%s AND i.tipo='Pocion'
              ORDER BY i.poder DESC""", (pid,))
        if not pociones:
            return
        ok, _ = m.llamar(conn, "sp_usar_pocion", (pid, pociones[0]["id_item"]))
        if not ok:
            return


def hacer_lugar(conn, pid):
    """Como lo haria un jugador: tira el item de menos provecho por kilo."""
    filas = m.consultar(conn, """SELECT i.id_item, i.tipo, i.peso, i.poder, inv.cantidad
          FROM Inventario inv JOIN Item i ON i.id_item=inv.id_item
         WHERE inv.id_personaje=%s AND i.tipo IN ('Arma','Armadura')""", (pid,))
    armas = sorted((f for f in filas if f["tipo"] == "Arma"), key=lambda f: -f["poder"])
    protegido = armas[0]["id_item"] if armas else None   # no tirar la mejor arma
    cand = [f for f in filas if f["id_item"] != protegido] or filas
    if not cand:
        return False
    peor = max(cand, key=lambda f: f["peso"] / (f["poder"] + 1))
    ok, _ = m.llamar(conn, "sp_descartar_item", (pid, peor["id_item"], 1))
    return ok


def combatir_haciendo_lugar(conn, pid):
    for _ in range(8):
        ok, err = m.llamar(conn, "sp_combatir", (pid,))
        if ok or "R1" not in err:
            return
        if not hacer_lugar(conn, pid):
            return


def jugar_partida(conn, clase, nombre):
    pid, _ = m.crear_personaje(conn, nombre, clase)
    for i, sala in enumerate(RUTA):
        curarse(conn, pid)
        combatir_haciendo_lugar(conn, pid)
        e = cargar(conn, pid)
        if e["estado"] != "Activo":
            return pid, e
        if i + 1 < len(RUTA):
            ok, err = m.llamar(conn, "sp_mover", (pid, RUTA[i + 1]))
            if not ok:
                print("   bot no pudo moverse:", err)
                return pid, e
    return pid, cargar(conn, pid)


conn = m.conectar()
print("== 1. Final alcanzable (ganar) ==")
resultados = {}
for clase, nombre in ((1, "BotGuerrero"), (2, "BotMago"), (3, "BotArquero")):
    nombre = nombre + str(os.getpid())
    pid, e = jugar_partida(conn, clase, nombre)
    resultados[e["clase"]] = e["estado"]
    print(f"   {e['clase']}: estado={e['estado']} nivel={e['nivel']} vida={e['vida_actual']}/{e['vida_maxima']}")
chequear("al menos una clase puede ganar derrotando al jefe", "Gano" in resultados.values())

print("== 2. Final alcanzable (perder) ==")
chequear("el personaje Thorn del seed termino Muerto (R9)",
         m.consultar(conn, "SELECT estado FROM Personaje WHERE nombre='Thorn'")[0]["estado"] == "Muerto")

print("== 3. La base rechaza lo que debe rechazar ==")
pid, _ = m.crear_personaje(conn, "Rechazos" + str(os.getpid()), 1)
ok, err = m.llamar(conn, "sp_mover", (pid, 2))
chequear("R4: no se puede avanzar sin derrotar al monstruo (" + err[:45] + ")", not ok)
ok, err = m.llamar(conn, "sp_combatir", (pid,))
ok, err = m.llamar(conn, "sp_mover", (pid, 8))
chequear("R4: no se puede saltar a una sala no conectada", not ok)
ok, err = m.llamar(conn, "sp_combatir", (pid,))
chequear("no se puede volver a combatir contra el mismo monstruo", not ok)
try:
    m.consultar(conn, "INSERT INTO Inventario VALUES (%s, 5, 50)", (pid,))
    r1 = True
except Exception:
    r1 = False
chequear("R1: 50 hachas de guerra no entran en la mochila (trigger)", not r1)
try:
    m.consultar(conn, "INSERT INTO Inventario VALUES (%s, 3, 0)", (pid,))
    r6 = True
except Exception:
    r6 = False
chequear("R6: cantidad 0 rechazada (CHECK)", not r6)
try:
    m.consultar(conn, "UPDATE Personaje SET vida_actual = vida_maxima + 1 WHERE id_personaje=%s", (pid,))
    r3 = True
except Exception:
    r3 = False
chequear("R3: vida mayor al maximo rechazada (CHECK)", not r3)
try:
    m.consultar(conn, "INSERT INTO Monstruo (nombre,vida,danio,exp_recompensa,es_jefe,id_sala) VALUES ('Intruso',1,1,0,0,1)")
    r5 = True
except Exception:
    r5 = False
chequear("R5: segundo monstruo en la misma sala rechazado (UNIQUE)", not r5)

print("== 4. R2: transaccion con ROLLBACK ==")
antes = m.consultar(conn, "SELECT COUNT(*) n FROM Inventario WHERE id_personaje=%s", (pid,))[0]["n"]
with conn.cursor() as cur:
    cur.callproc("sp_demo_saqueo_fallido", (pid,))
    while cur.nextset():
        pass
despues = m.consultar(conn, "SELECT COUNT(*) n FROM Inventario WHERE id_personaje=%s", (pid,))[0]["n"]
chequear("el saqueo fallido no dejo items a medias", antes == despues)

print()
print("TODO OK" if not fallos else f"FALLARON {len(fallos)} CHEQUEOS")
sys.exit(1 if fallos else 0)