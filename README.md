# RPG Bases: una base de datos que se juega

RPG por turnos de consola desarrollado para el Trabajo Práctico Integrador de **Informática II (UNNE)**. Creás un personaje (*Guerrero*, *Mago* o *Arquero*), recorrés una mazmorra de 15 salas con bifurcaciones, derrotás un monstruo por sala, juntás botín y experiencia (XP), y ganás al derrotar al **Dragón ancestral** en la última sala. Perdés si tu vida llega a 0.

**Las reglas del juego viven en la base de datos** (`CHECK`, `UNIQUE`, triggers, vistas y procedimientos con transacciones). La aplicación en Python (`rpg_bases.py`) solo las invoca y muestra lo que la base responde.

---

## Requisitos previos

- **MySQL 8.0.16+** o **MariaDB 10.2+** (por ejemplo mediante **XAMPP**, Laragon o instalación local; es necesario que las restricciones `CHECK` estén activas).
- **Python 3.9+** instalado y agregado al `PATH`.

> **Importante:** Antes de instalar o jugar, asegurate de abrir el panel de control de **XAMPP** (o tu gestor local) e iniciar el módulo **MySQL**.

---

## Opción A: Instalación y ejecución rápida en Windows (Recomendada)

El proyecto incluye dos scripts automatizados para Windows:

1. **Iniciar el motor de base de datos:** Abrí XAMPP y hacé clic en **Start** junto a **MySQL**.
2. **Ejecutar `Instalar RPG Bases!!!.bat`:** Hacé doble clic en `Instalar RPG Bases!!!.bat`. Este script:
   - Verifica que el proceso `mysqld.exe` esté corriendo.
   - Crea el entorno virtual de Python (`venv`) e instala `PyMySQL`.
   - Comprueba si la base `rpg_bases` ya existe (te avisa si ya está instalada o te permite reiniciarla de cero) y carga `rpg_bases.sql`.
3. **Ejecutar `Jugar RPG Bases!.bat`:** Hacé doble clic en `Jugar RPG Bases!.bat` para abrir el juego en consola.

---

## Opción B: Ejecución manual y solución de problemas (Si `Jugar RPG Bases!.bat` o `Instalar RPG Bases!!!.bat` fallan)

Si al abrir `Instalar RPG Bases!!!.bat` o `Jugar RPG Bases!.bat` la ventana se cierra, aparece un error de rutas del entorno virtual o no encuentra `mysql.exe`, seguí estos pasos manuales abriendo una terminal (**CMD** o **PowerShell**) dentro de la carpeta del proyecto:

### 1. Solucionar error `Fatal error in launcher` (carpeta `venv` copiada de otra PC)
Los entornos virtuales de Python guardan la ruta exacta de la computadora donde fueron creados. Si descargaste el proyecto con una carpeta `venv` ya creada en otra máquina, **borrá la carpeta `venv`** antes de continuar:
```cmd
rmdir /s /q venv
```

### 2. Cargar manualmente la base de datos (`rpg_bases.sql`)
Con MySQL corriendo en XAMPP, ejecutá en la consola:
```cmd
mysql -u root -p < rpg_bases.sql
```
- Si tu usuario `root` no tiene contraseña (configuración por defecto en XAMPP), simplemente presioná **Enter** cuando te pida el password.
- **Si dice que `"mysql" no se reconoce como un comando`**, usá la ruta completa al ejecutable de XAMPP:
  ```cmd
  C:\xampp\mysql\bin\mysql.exe -u root -p < rpg_bases.sql
  ```

### 3. Instalar `PyMySQL` manualmente
Creá un entorno virtual limpio e instalá el conector:
```cmd
python -m venv venv
venv\Scripts\activate
python -m pip install -r requirements.txt
```
*(Alternativa sin entorno virtual: podés instalar la librería directo en tu Python global con `python -m pip install PyMySQL`).*

### 4. Configurar variables de conexión (solo si tu MySQL tiene contraseña)
Por defecto, el juego se conecta a `localhost:3306`, usuario `root`, sin contraseña y base `rpg_bases`. Si tu servidor tiene clave o usa otro puerto/usuario, definilo en la terminal antes de jugar:
```cmd
set RPG_BASES_PASSWORD=tu_contrasena
:: Opcionales: RPG_BASES_HOST, RPG_BASES_PORT, RPG_BASES_USER, RPG_BASES_DB
```
*(En PowerShell usá: `$env:RPG_BASES_PASSWORD="tu_contrasena"`).*

### 5. Iniciar el juego manualmente (Si no tienes PyMySQL, recuerda ir a la raíz y ejecutar venv\Scripts\activate luego de abrir el cmd)
```cmd
python rpg_bases.py
```

---

## Cómo se juega

1. **Menú principal:** Elegí **Nuevo personaje** (seleccionás clase y nombre) o **Continuar personaje** (ya vienen cargados 6 personajes de prueba: *Aldric*, *Mirel*, *Sylva*, *Thorn*, *Luna* y *Kael*).
2. **En cada sala:** Podés **Combatir** al monstruo, **Moverse** por las salidas disponibles, ver la **Mochila**, **Usar poción** o **Tirar ítem**.
3. **Reglas clave durante la partida:**
   - Para avanzar a otra sala primero debés derrotar al monstruo de la sala actual (**R4**).
   - Si al ganar el combate el botín supera la capacidad de carga de tu mochila (**R1**), la transacción ejecuta `ROLLBACK` y **el combate se revierte completo** (**R2**): descartá algún ítem pesado con *"Tirar ítem"* y volvé a combatir.
4. **Final de la partida:** Ganás al vencer al *Dragón ancestral* en la sala 15 (**R10**); perdés si tu vida cae a 0 (**R9**).

> **Ruta de victoria recomendada:** `1 -> 2 -> 3 -> 5 -> 8 -> 11 -> 13 -> 14 -> 15`. Curate con pociones antes de los combates de las últimas salas y administrá el peso de la mochila.

---

## Modelo de datos

Diagramas del diseño (carpeta `imagenes/`):

**MER — Modelo Entidad-Relación**

![MER](imagenes/MER%20FS.png)

**MR — Modelo Relacional**

![MR](imagenes/MR%20FS.png)

## Dónde vive cada regla en la base de datos

| Regla | Mecanismo en la base (`rpg_bases.sql`) |
|---|---|
| **R1** Peso de la mochila $\le$ capacidad | Triggers `trg_inventario_bi` y `trg_inventario_bu` |
| **R2** Botín atómico | Transacción con `ROLLBACK` en `sp_combatir` |
| **R3** Vida entre $0$ y máxima | `CHECK chk_pers_vida` (y coherencia en `chk_pers_muerto`) |
| **R4 / R12** Avanzar solo a sala conectada, con monstruo vencido y partida activa | Trigger `trg_personaje_bu` |
| **R5** Un monstruo por sala | `UNIQUE` + `NOT NULL` en `Monstruo.id_sala` |
| **R6** Cantidades mayores a $0$ | `CHECK` en `Inventario` y `Botin` |
| **R7** XP al ganar | `sp_combatir` (misma transacción) |
| **R8** Nivel $= 1 + \text{XP DIV } 100$ | Vistas `v_estado_personaje` y `v_ranking` |
| **R9** Derrota $\Rightarrow$ `Muerto` | `sp_combatir` |
| **R10** Vencer al jefe $\Rightarrow$ `Gano` | `sp_combatir` |
| **R11** Un solo combate por par personaje-monstruo | `UNIQUE (id_personaje, id_monstruo)` en `Combate` |

---

## Verificación automática

El script `tests/partida_automatica.py` juega partidas completas con un bot que invoca únicamente los procedimientos almacenados de la base, comprueba que los dos finales (*Ganó* y *Muerto*) son alcanzables y verifica que cada restricción rechace las operaciones inválidas:

```cmd
python tests/partida_automatica.py
```

---

## Estructura de archivos del proyecto

```text
rpg_bases.sql                 Script SQL completo (DDL, triggers, vistas, SPs, datos, 10 consultas, transacciones)
rpg_bases.py                  Aplicación de consola en Python
Instalar RPG Bases!!!.bat     Instalador automatizado para Windows (verifica MySQL, crea venv y carga la BD)
Jugar RPG Bases!.bat          Lanzador directo del juego para Windows
requirements.txt              Dependencias de Python (PyMySQL)
tests/partida_automatica.py   Bot de verificación automática de finales y reglas
README.md                     Guía de instalación, ejecución manual y solución de problemas
imagenes/                     Diagramas MER, modelo relacional y flujos del sistema
```