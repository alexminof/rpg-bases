@echo off
setlocal enabledelayedexpansion
chcp 65001 >nul
cd /d "%~dp0"

echo ============================================================
echo   INSTALADOR - RPG Bases: una base de datos que se juega
echo ============================================================
echo.

:: 1. Verificar que el servicio MySQL / MariaDB (XAMPP) este corriendo
echo [1/4] Verificando servicio MySQL / MariaDB (XAMPP)...
tasklist /FI "IMAGENAME eq mysqld.exe" 2>NUL | find /I "mysqld.exe" >NUL
if errorlevel 1 (
    echo [ERROR] No se detecto el proceso mysqld.exe en ejecucion.
    echo         Por favor, abri el panel de XAMPP ^(o Laragon^) e inicia el modulo MySQL,
    echo         y luego volve a ejecutar este instalador.
    echo.
    pause
    exit /b 1
)
echo       [OK] Servicio MySQL / MariaDB activo.

:: 2. Verificar Python y entorno virtual (recrea venv si viene roto de otra PC)
echo.
echo [2/4] Verificando entorno Python...
python --version >nul 2>&1
if errorlevel 1 (
    echo [ERROR] No se encontro Python en el sistema. Instalalo o agregalo al PATH.
    pause
    exit /b 1
)

if exist "venv\Scripts\python.exe" (
    "venv\Scripts\python.exe" --version >nul 2>&1
    if errorlevel 1 (
        echo       [AVISO] Entorno virtual de otra PC detectado. Recreando...
        rmdir /s /q venv
    )
)

if not exist "venv\Scripts\python.exe" (
    echo       Creando entorno virtual ^(venv^)...
    python -m venv venv
) else (
    echo       [OK] Entorno virtual funcional.
)

echo [3/4] Instalando dependencias ^(PyMySQL^)...
call venv\Scripts\activate.bat
python -m pip install -q -r requirements.txt
if errorlevel 1 (
    echo [ERROR] Fallo la instalacion de dependencias.
    pause
    exit /b 1
)
echo       [OK] Dependencias instaladas.

:: 3. Localizar cliente mysql.exe
set "MYSQL_EXE="
where mysql >nul 2>&1
if not errorlevel 1 (
    set "MYSQL_EXE=mysql"
) else if exist "C:\xampp\mysql\bin\mysql.exe" (
    set "MYSQL_EXE=C:\xampp\mysql\bin\mysql.exe"
) else if exist "C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysql.exe" (
    set "MYSQL_EXE=C:\laragon\bin\mysql\mysql-8.0.30-winx64\bin\mysql.exe"
)

if "%MYSQL_EXE%"=="" (
    echo.
    echo [AVISO] No se encontro mysql.exe automaticamente.
    set /p "MYSQL_EXE=Ingresa la ruta completa a mysql.exe: "
)

:: 4. Verificar si la base de datos ya existe e instalar/reinstalar
echo.
echo [4/4] Configurando base de datos 'rpg_bases'...
set /p "DB_USER=Usuario de MySQL/MariaDB (Enter para 'root'): "
if "%DB_USER%"=="" set "DB_USER=root"

set /p "DB_PASS=Contrasena de MySQL/MariaDB (Enter si no tiene): "

if "%DB_PASS%"=="" (
    set "MYSQL_CMD="%MYSQL_EXE%" -u %DB_USER%"
) else (
    set "MYSQL_CMD="%MYSQL_EXE%" -u %DB_USER% -p%DB_PASS%"
)

:: Comprobar conexion y existencia previa de la base
%MYSQL_CMD% -N -s -e "SELECT SCHEMA_NAME FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME='rpg_bases';" > "%TEMP%\rpg_check.txt" 2>nul
if errorlevel 1 (
    del "%TEMP%\rpg_check.txt" >nul 2>&1
    echo.
    echo [ERROR] No se pudo conectar a MySQL/MariaDB con ese usuario/contrasena.
    pause
    exit /b 1
)

set "DB_EXISTS="
set /p DB_EXISTS=<"%TEMP%\rpg_check.txt"
del "%TEMP%\rpg_check.txt" >nul 2>&1

if /I "%DB_EXISTS%"=="rpg_bases" (
    echo.
    echo [INFO] El juego RPG Bases YA ESTA INSTALADO ^(la base 'rpg_bases' ya existe^).
    set /p "REINSTALAR=Queres reiniciar la base de datos de cero? (S/N, Enter para N): "
    if /I not "!REINSTALAR!"=="S" (
        echo.
        echo ============================================================
        echo   Instalacion verificada. Ya podes ejecutar Jugar RPG Bases!.bat
        echo ============================================================
        pause
        exit /b 0
    )
    echo       Reiniciando base de datos...
)

%MYSQL_CMD% < rpg_bases.sql >nul
if errorlevel 1 (
    echo.
    echo [ERROR] Ocurrio un error al cargar rpg_bases.sql.
    pause
    exit /b 1
)

echo.
echo ============================================================
echo   [LISTO] RPG Bases instalado correctamente.
echo   Ya podes iniciar el juego haciendo doble clic en Jugar RPG Bases!.bat
echo ============================================================
pause