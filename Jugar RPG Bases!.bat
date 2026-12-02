@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"

:: 1. Verificar que MySQL / MariaDB este corriendo
tasklist /FI "IMAGENAME eq mysqld.exe" 2>NUL | find /I "mysqld.exe" >NUL
if errorlevel 1 (
    echo [ERROR] MySQL/MariaDB no esta corriendo.
    echo         Inicia MySQL desde el panel de XAMPP antes de jugar.
    pause
    exit /b 1
)

:: 2. Verificar que exista el entorno virtual
if not exist "venv\Scripts\python.exe" (
    echo [AVISO] No se encontro el entorno virtual. Ejecuta primero Instalar RPG Bases!!!.bat
    pause
    exit /b 1
)

call venv\Scripts\activate.bat

:: 3. Configuracion de conexion (por defecto root sin contrasena)
set "RPG_BASES_USER=root"
set "RPG_BASES_PASSWORD="

set /p "INPUT_PASS=Contrasena de MySQL/MariaDB (Enter si no tiene): "
if not "%INPUT_PASS%"=="" set "RPG_BASES_PASSWORD=%INPUT_PASS%"

cls
python rpg_bases.py
pause