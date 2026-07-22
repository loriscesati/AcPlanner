@echo off
cd /d %~dp0

echo [1/6] Flutter clean
call flutter clean
if errorlevel 1 goto :error

echo [2/6] Flutter pub get
call flutter pub get
if errorlevel 1 goto :error

echo [3/6] Build backend exe
pyinstaller --clean ac_backend.spec
if errorlevel 1 goto :error

echo [4/6] Build Flutter Windows release
call flutter build windows --release
if errorlevel 1 goto :error

echo [5/6] Copy backend into Flutter assets
copy /Y dist\ac_backend.exe build\windows\x64\runner\Release\data\flutter_assets\assets\bin\ac_backend.exe
if errorlevel 1 goto :error

echo [6/6] Build Inno Setup installer
set "ISCC_EXE=iscc"
where iscc >nul 2>nul
if %errorlevel% equ 0 goto :run_inno

if exist "C:\Program Files (x86)\Inno Setup 6\iscc.exe" (
    set "ISCC_EXE=C:\Program Files (x86)\Inno Setup 6\iscc.exe"
    goto :run_inno
)

echo.
echo [INFO] Inno Setup ^(iscc^) non e' installato o non e' nel PATH.
echo Salto la creazione dell'installer guidato ^(.exe^).
echo L'applicazione portatile compilata e' comunque pronta all'uso!
goto :end_inno

:run_inno
"%ISCC_EXE%" installer\acplanner.iss
if errorlevel 1 goto :error

:end_inno

echo.
echo BUILD COMPLETATA CON SUCCESSO
if not "%1"=="--no-pause" if not "%2"=="--no-pause" pause
exit /b 0

:error
echo.
echo ERRORE DURANTE LA BUILD
if not "%1"=="--no-pause" if not "%2"=="--no-pause" pause
exit /b 1