# Ejecutar con hot reload (Windows / Linux)

El entorno local ya tiene Flutter 3.50.1 + Dart 3.14, VS Code con extensiones
Dart/Flutter y Visual Studio Build Tools 2022 con MSVC, CMake y Windows SDK.

## Desde VS Code (recomendado)

1. Abrir en VS Code la ruta corta `C:\lycoris` ( junction a esta carpeta; evita el
   límite de 260 caracteres de MSBuild). Hasta cerrar sesión y volver a entrar,
   abre VS Code como Administrador para que los symlinks de plugins funcionen.
2. Elegir en **Run and Debug** una de estas configuraciones:
   - `Lycoris Hostelería · Windows (hot reload)`
   - `Lycoris POS · Windows (hot reload)`
   - `Lycoris Inventario · Windows (hot reload)`
3. Presionar **F5**.
4. En el terminal integrado:
   - `r` → hot reload (aplica cambios de Dart sin perder el estado).
   - `R` → hot restart (reinicia la app y el estado).
   - `q` → cerrar la app.

Los perfiles están en `.vscode/launch.json` y usan `console: terminal` para
poder escribir `r`/`R`.

## Desde terminal

```powershell
cd C:\lycoris
C:\Users\Restaurante\flutter\bin\flutter.bat run -d windows -t lib/main_hosteleria.dart
C:\Users\Restaurante\flutter\bin\flutter.bat run -d windows -t lib/main_pos.dart
C:\Users\Restaurante\flutter\bin\flutter.bat run -d windows -t lib/main.dart
```

Hasta cerrar sesión y volver a entrar, ejecuta ese terminal como **Administrador**.

La primera vez compila los binarios nativos de Windows; después de eso, los
cambios en Dart se ven con `r` en segundos, sin `flutter build`.

## Verificación del entorno

```powershell
flutter doctor -v
```

Los avisos de **Android toolchain** y **Chrome** son normales en esta máquina y
no afectan la ejecución en Windows. Lo importante es que **Flutter**,
**Visual Studio** y **Windows (desktop)** figuren con `✓`.

## Linux (Ubuntu, igual que en Windows)

El entorno ya tiene Flutter + GTK3 + CMake/Ninja (Linux toolchain ✓).

### Desde script (recomendado)

```bash
./run_linux.sh pos         # main_pos.dart
./run_linux.sh hosteleria  # main_hosteleria.dart
./run_linux.sh inventario  # main.dart
```

Igual que en Windows: en la terminal `r` → hot reload, `R` → hot restart, `q` → salir.

### Desde VS Code

En **Run and Debug** elige una configuración `· Linux (hot reload)` y F5.

### Desde terminal

```bash
flutter run -d linux -t lib/main_pos.dart
flutter run -d linux -t lib/main_hosteleria.dart
flutter run -d linux -t lib/main.dart
```

Notas:
- `run_linux.sh` exporta `GDK_BACKEND=x11`: en Ubuntu 26.04/Wayland el schema
  de gsettings del sistema ya no trae la clave `antialiasing` y GTK3 aborta;
  por X11 se lee del XSETTINGS del servidor y no crashea.
- La primera vez compila los binarios nativos de Linux; después los cambios en
  Dart se ven con `r` en segundos.
- `flutter doctor -v` debe mostrar `✓ Linux toolchain`.
