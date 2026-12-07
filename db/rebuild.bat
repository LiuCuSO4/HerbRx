@echo off
rem HerbRx - rebuild database from db/parts in fixed order
setlocal
set MYSQL=D:\MySQL\mysql-8.0.28-winx64\bin\mysql.exe
if not exist "%MYSQL%" set MYSQL=mysql
cd /d "%~dp0.."

echo [1/8] create database
"%MYSQL%" -u root -p123456 --default-character-set=utf8mb4 < db\parts\00_create.sql || goto :err

for %%f in (10_base_schema.sql 11_base_seed.sql 20_pharm_schema.sql 21_pharm_seed.sql 30_presc_schema.sql 31_presc_seed.sql) do (
  echo [..] db\parts\%%f
  "%MYSQL%" -u root -p123456 --default-character-set=utf8mb4 herb_rx < db\parts\%%f || goto :err
)

echo [..] db\03_rules.sql
"%MYSQL%" -u root -p123456 --default-character-set=utf8mb4 herb_rx < db\03_rules.sql || goto :err

echo [..] db\04_demo.sql
"%MYSQL%" -u root -p123456 --default-character-set=utf8mb4 --force herb_rx < db\04_demo.sql

echo.
echo done. check: 
"%MYSQL%" -u root -p123456 --default-character-set=utf8mb4 -e "select (select count(*) from herb_rx.Doctor) as doctors, (select count(*) from herb_rx.Herb) as herbs, (select count(*) from herb_rx.Prescription) as presc;"
goto :eof

:err
echo.
echo FAILED: see the error above.
exit /b 1