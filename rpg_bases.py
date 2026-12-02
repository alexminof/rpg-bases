#!/usr/bin/env python3
"""
RPG BASES - aplicacion de consola (Hito 4).

REGLA DE ORO: esta aplicacion NO implementa reglas del juego. Todo lo que
es una regla (peso de la mochila, avanzar de sala, resultado del combate,
botin, experiencia, muerte, victoria, nivel) vive en la base de datos y aca
solo se invoca:

    sp_crear_personaje, sp_combatir, sp_mover, sp_usar_pocion, sp_descartar_item
    vistas v_estado_personaje y v_ranking

Cuando la base rechaza algo (trigger, CHECK, SIGNAL), la app muestra el
mensaje tal cual lo devolvio la base. Lo que si hace la app es presentar
informacion (SELECT) y pedir datos al jugador.
"""
import os
import sys

import pymysql
import pymysql.cursors

CONFIG = {
    "host": os.environ.get("RPG_BASES_HOST", "localhost"),
    "port": int(os.environ.get("RPG_BASES_PORT", "3306")),
    "user": os.environ.get("RPG_BASES_USER", "root"),
    "password": os.environ.get("RPG_BASES_PASSWORD", ""),
    "database": os.environ.get("RPG_BASES_DB", "rpg_bases"),
    "charset": "utf8mb4",
    "autocommit": True,  # las transacciones las manejan los procedimientos
    "cursorclass": pymysql.cursors.DictCursor,
}
if os.environ.get("RPG_BASES_SOCKET"):
    CONFIG["unix_socket"] = os.environ["RPG_BASES_SOCKET"]


# ---------------------------------------------------------------- acceso a la base
def conectar():
    try:
        return pymysql.connect(**CONFIG)
    except pymysql.MySQLError as e:
        sys.exit(
            f"No se pudo conectar a la base ({e}).\n"
            "Revisa que XAMPP / MySQL / MariaDB este corriendo, que hayas ejecutado instalar.bat\n"
            "y las variables RPG_BASES_USER / RPG_BASES_PASSWORD (ver README)."
        )


def consultar(conn, sql, args=()):
    with conn.cursor() as cur:
        cur.execute(sql, args)
        return cur.fetchall()


def llamar(conn, proc, args=()):
    """Invoca un procedimiento. Devuelve (ok, mensaje_de_error)."""
    try:
        with conn.cursor() as cur:
            cur.callproc(proc, args)
            while cur.nextset():
                pass
        return True, ""
    except pymysql.MySQLError as e:
        return False, e.args[1] if len(e.args) > 1 else str(e)


def crear_personaje(conn, nombre, id_clase):
    """Invoca sp_crear_personaje. Devuelve (id_personaje, None) o (None, error)."""
    try:
        with conn.cursor() as cur:
            cur.execute("CALL sp_crear_personaje(%s, %s, @nuevo)", (nombre, id_clase))
            while cur.nextset():
                pass
            cur.execute("SELECT @nuevo AS id")
            return cur.fetchone()["id"], None
    except pymysql.MySQLError as e:
        return None, e.args[1] if len(e.args) > 1 else str(e)


# ---------------------------------------------------------------- entrada
def pedir(texto):
    try:
        return input(texto).strip()
    except EOFError:
        print()
        sys.exit(0)


def pedir_numero(texto, validos):
    while True:
        v = pedir(texto)
        if v.isdigit() and int(v) in validos:
            return int(v)
        print("  Opcion invalida.")


def linea():
    print("-" * 60)


# ---------------------------------------------------------------- pantallas
def mostrar_estado(conn, id_pers):
    e = consultar(conn, "SELECT * FROM v_estado_personaje WHERE id_personaje=%s", (id_pers,))[0]
    linea()
    print(f"{e['nombre']}  ({e['clase']})   Nivel {e['nivel']}   XP {e['experiencia']}")
    print(f"Vida {e['vida_actual']}/{e['vida_maxima']}   "
          f"Mochila {e['peso_actual']}/{e['capacidad_carga']}   Estado: {e['estado']}")
    print(f"Sala actual: {e['sala_actual']}")
    linea()
    return e


def mostrar_sala(conn, e):
    m = consultar(conn, """
        SELECT m.nombre, m.vida, m.danio, m.exp_recompensa, m.es_jefe,
               EXISTS (SELECT 1 FROM Combate c
                        WHERE c.id_monstruo = m.id_monstruo
                          AND c.id_personaje = %s AND c.resultado = 'Victoria') AS derrotado
          FROM Monstruo m WHERE m.id_sala = %s""", (e["id_personaje"], e["id_sala_actual"]))[0]
    etiqueta = " [JEFE FINAL]" if m["es_jefe"] else ""
    if m["derrotado"]:
        print(f"El monstruo de esta sala ({m['nombre']}) ya fue derrotado.")
    else:
        print(f"Te enfrenta: {m['nombre']}{etiqueta}  vida {m['vida']}, danio {m['danio']}, "
              f"da {m['exp_recompensa']} XP")
    return m["derrotado"]


def ver_inventario(conn, id_pers):
    filas = consultar(conn, """
        SELECT i.id_item, i.nombre, i.tipo, i.peso, i.poder, inv.cantidad
          FROM Inventario inv JOIN Item i ON i.id_item = inv.id_item
         WHERE inv.id_personaje = %s ORDER BY i.tipo, i.nombre""", (id_pers,))
    if not filas:
        print("  (mochila vacia)")
    for f in filas:
        print(f"  [{f['id_item']:>2}] {f['nombre']:<18} {f['tipo']:<9} x{f['cantidad']:<3} "
              f"peso {f['peso']:<3} poder {f['poder']}")
    return filas


def accion_combatir(conn, id_pers):
    antes = consultar(conn, "SELECT vida_actual FROM Personaje WHERE id_personaje=%s", (id_pers,))[0]
    ok, err = llamar(conn, "sp_combatir", (id_pers,))
    if not ok:
        print(f"  No se pudo combatir: {err}")
        return
    c = consultar(conn, "SELECT resultado FROM Combate WHERE id_personaje=%s "
                        "ORDER BY id_combate DESC LIMIT 1", (id_pers,))[0]
    despues = consultar(conn, "SELECT vida_actual FROM Personaje WHERE id_personaje=%s", (id_pers,))[0]
    if c["resultado"] == "Victoria":
        print(f"  ¡VICTORIA! Perdiste {antes['vida_actual'] - despues['vida_actual']} de vida. "
              "Recibiste experiencia y botin (mira tu mochila).")
    else:
        print("  DERROTA. Caiste en combate.")


def accion_mover(conn, e):
    destinos = consultar(conn, """
        SELECT s.id_sala, s.nombre, c.direccion
          FROM ConexionSala c JOIN Sala s ON s.id_sala = c.id_sala_destino
         WHERE c.id_sala_origen = %s ORDER BY c.direccion, s.nombre""", (e["id_sala_actual"],))
    print("Salidas:")
    for d in destinos:
        print(f"  [{d['id_sala']:>2}] {d['direccion']:<6} -> {d['nombre']}")
    ids = {d["id_sala"] for d in destinos} | {0}
    elegido = pedir_numero("Ir a la sala numero (0 = cancelar): ", ids)
    if elegido == 0:
        return
    ok, err = llamar(conn, "sp_mover", (e["id_personaje"], elegido))
    print("  Te moviste." if ok else f"  No podes moverte: {err}")


def accion_pocion(conn, id_pers):
    pociones = [f for f in ver_inventario(conn, id_pers) if f["tipo"] == "Pocion"]
    if not pociones:
        print("  No tenes pociones.")
        return
    ids = {p["id_item"] for p in pociones} | {0}
    elegido = pedir_numero("Pocion a usar (0 = cancelar): ", ids)
    if elegido:
        ok, err = llamar(conn, "sp_usar_pocion", (id_pers, elegido))
        print("  Te curaste." if ok else f"  No se pudo: {err}")


def accion_descartar(conn, id_pers):
    filas = ver_inventario(conn, id_pers)
    if not filas:
        return
    por_id = {f["id_item"]: f for f in filas}
    elegido = pedir_numero("Item a tirar (0 = cancelar): ", set(por_id) | {0})
    if not elegido:
        return
    cant = pedir_numero(f"Cuantos (1-{por_id[elegido]['cantidad']}): ",
                        set(range(1, por_id[elegido]["cantidad"] + 1)))
    ok, err = llamar(conn, "sp_descartar_item", (id_pers, elegido, cant))
    print("  Listo." if ok else f"  No se pudo: {err}")


def pantalla_final(e):
    linea()
    if e["estado"] == "Gano":
        print("¡DERROTASTE AL JEFE FINAL! La mazmorra es tuya. ¡GANASTE!")
    else:
        print("Tu aventura termino: el personaje murio. FIN DE LA PARTIDA.")
    print(f"{e['nombre']} termino en nivel {e['nivel']} con {e['experiencia']} XP.")
    linea()


def jugar(conn, id_pers):
    while True:
        e = mostrar_estado(conn, id_pers)
        if e["estado"] != "Activo":
            pantalla_final(e)
            return
        derrotado = mostrar_sala(conn, e)
        print("\n 1) Combatir   2) Moverse   3) Mochila   4) Usar pocion   "
              "5) Tirar item   0) Volver")
        op = pedir_numero("> ", {0, 1, 2, 3, 4, 5})
        if op == 0:
            return
        if op == 1:
            accion_combatir(conn, id_pers)
        elif op == 2:
            accion_mover(conn, e)
        elif op == 3:
            ver_inventario(conn, id_pers)
        elif op == 4:
            accion_pocion(conn, id_pers)
        elif op == 5:
            accion_descartar(conn, id_pers)


def nuevo_personaje(conn):
    clases = consultar(conn, "SELECT * FROM Clase ORDER BY id_clase")
    for c in clases:
        print(f"  [{c['id_clase']}] {c['nombre']:<9} vida {c['vida_base']:<4} "
              f"carga {c['capacidad_base']:<3} danio {c['danio_base']}")
    id_clase = pedir_numero("Clase: ", {c["id_clase"] for c in clases})
    nombre = pedir("Nombre del personaje: ")
    if not nombre:
        print("  El nombre no puede estar vacio.")
        return None
    nuevo, err = crear_personaje(conn, nombre, id_clase)
    if err:
        print(f"  No se pudo crear: {err}")
    return nuevo


def elegir_personaje(conn):
    filas = consultar(conn, "SELECT id_personaje, nombre, clase, nivel, estado FROM v_ranking "
                            "ORDER BY id_personaje")
    if not filas:
        print("  Todavia no hay personajes.")
        return None
    for f in filas:
        print(f"  [{f['id_personaje']}] {f['nombre']:<12} {f['clase']:<9} nivel {f['nivel']}  {f['estado']}")
    elegido = pedir_numero("Personaje (0 = cancelar): ", {f["id_personaje"] for f in filas} | {0})
    return elegido or None


def ranking(conn):
    filas = consultar(conn, "SELECT * FROM v_ranking "
                            "ORDER BY (estado = 'Gano') DESC, victorias DESC, experiencia DESC")
    linea()
    print(f"{'#':<3}{'Personaje':<12}{'Clase':<10}{'Nivel':<7}{'XP':<6}{'Victorias':<10}Estado")
    for i, f in enumerate(filas, 1):
        print(f"{i:<3}{f['nombre']:<12}{f['clase']:<10}{f['nivel']:<7}{f['experiencia']:<6}"
              f"{f['victorias']:<10}{f['estado']}")
    linea()


def main():
    conn = conectar()
    print("=" * 60)
    print("   RPG BASES - derrota al dragon ancestral para ganar")
    print("=" * 60)
    while True:
        print("\n 1) Nuevo personaje   2) Continuar personaje   3) Ranking   0) Salir")
        op = pedir_numero("> ", {0, 1, 2, 3})
        if op == 0:
            break
        if op == 1:
            nuevo = nuevo_personaje(conn)
            if nuevo:
                jugar(conn, nuevo)
        elif op == 2:
            elegido = elegir_personaje(conn)
            if elegido:
                jugar(conn, elegido)
        else:
            ranking(conn)
    conn.close()


if __name__ == "__main__":
    main()
