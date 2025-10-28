# Vista previa del instalador DMG de macOS / macOS DMG Installer Preview

## Español

Cuando los usuarios descarguen y abran `GoAway-Installer.dmg`, verán lo siguiente:

### Contenido del DMG:
```
┌─────────────────────────────────────────┐
│  GoAway                                 │
│                                         │
│   ┌────────┐              ┌──────────┐ │
│   │        │              │          │ │
│   │ GoAway │    ───→      │  Apps    │ │
│   │  🔵    │              │  📁      │ │
│   │        │              │          │ │
│   └────────┘              └──────────┘ │
│                                         │
│  Arrastra el icono a la carpeta        │
│  de Aplicaciones para instalar         │
└─────────────────────────────────────────┘
```

### Proceso de instalación:

1. **Descargar**: Obtener `GoAway-Installer.dmg` desde GitHub Releases
2. **Abrir**: Hacer doble clic en el archivo DMG descargado
3. **Instalar**: Arrastrar el icono de GoAway a la carpeta "Applications"
4. **Ejecutar**: Abrir GoAway desde la carpeta de Aplicaciones
5. **Usar**: El icono aparecerá en la barra de menú del sistema

### Estructura del paquete .app:

```
GoAway.app/
├── Contents/
│   ├── Info.plist          # Metadatos de la aplicación
│   ├── MacOS/
│   │   └── GoAway          # Ejecutable binario
│   └── Resources/
│       └── AppIcon.icns    # Icono de la aplicación
```

---

## English

When users download and open `GoAway-Installer.dmg`, they will see the following:

### DMG Contents:
```
┌─────────────────────────────────────────┐
│  GoAway                                 │
│                                         │
│   ┌────────┐              ┌──────────┐ │
│   │        │              │          │ │
│   │ GoAway │    ───→      │  Apps    │ │
│   │  🔵    │              │  📁      │ │
│   │        │              │          │ │
│   └────────┘              └──────────┘ │
│                                         │
│  Drag icon to Applications folder      │
│  to install                            │
└─────────────────────────────────────────┘
```

### Installation Process:

1. **Download**: Get `GoAway-Installer.dmg` from GitHub Releases
2. **Open**: Double-click the downloaded DMG file
3. **Install**: Drag the GoAway icon to the "Applications" folder
4. **Run**: Open GoAway from the Applications folder
5. **Use**: The icon will appear in the system menu bar

### .app Package Structure:

```
GoAway.app/
├── Contents/
│   ├── Info.plist          # Application metadata
│   ├── MacOS/
│   │   └── GoAway          # Executable binary
│   └── Resources/
│       └── AppIcon.icns    # Application icon
```

---

## Technical Details / Detalles Técnicos

- **DMG Format**: UDZO (compressed, read-only)
- **Volume Name**: GoAway
- **App Bundle ID**: com.overjt.goaway
- **Minimum macOS**: 10.13 (High Sierra)
- **Architecture**: x86_64 (Intel)
- **App Type**: LSUIElement (menu bar only, no dock icon)
