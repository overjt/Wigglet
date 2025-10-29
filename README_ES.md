[![Build and Release](https://github.com/overjt/goaway/actions/workflows/main.yml/badge.svg)](https://github.com/overjt/goaway/actions/workflows/main.yml)

# GoAway

GoAway es una aplicación de bandeja del sistema multiplataforma que previene el salvapantallas y el bloqueo automático simulando movimientos sutiles del mouse.

## Características

- 🖱️ Previene el bloqueo de pantalla simulando movimientos imperceptibles del mouse
- 🎯 Integración con la bandeja del sistema para fácil acceso
- ⌨️ Atajo de teclado global para activar/desactivar (Cmd+Shift+J en macOS, Alt+Shift+J en otros)
- 🔄 Soporte multiplataforma (Linux, macOS, Windows)

## Instalación

### macOS

Descarga el **GoAway-Installer.dmg** desde la [última versión](https://github.com/overjt/goaway/releases/latest):

1. Abre el archivo DMG
2. Arrastra el ícono de GoAway a la carpeta de Aplicaciones
3. Ejecuta GoAway desde tu carpeta de Aplicaciones
4. La aplicación aparecerá en la bandeja del sistema

### Linux

Descarga el binario **goaway-linux-amd64** desde la [última versión](https://github.com/overjt/goaway/releases/latest):

```bash
chmod +x goaway-linux-amd64
./goaway-linux-amd64
```

### Windows

Descarga **goaway-windows-amd64.exe** desde la [última versión](https://github.com/overjt/goaway/releases/latest) y ejecútalo.

## Uso

Una vez ejecutándose, GoAway aparece en la bandeja del sistema:

- Haz clic en el ícono de la bandeja para habilitar/deshabilitar el movimiento del mouse
- Usa el atajo de teclado (Cmd+Shift+J en macOS, Alt+Shift+J en otros) para activar/desactivar
- Haz clic en "Quit" en el menú para salir de la aplicación

## Compilar desde el código fuente

Consulta la [Guía de desarrollo](.github/copilot-instructions.md) para instrucciones detalladas de compilación.

## Licencia

MIT
