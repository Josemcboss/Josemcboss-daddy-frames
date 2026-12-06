# Daddy Frames — plan y estructura

Flujo: **Point → Shoot → Develop**. Sin cuenta Apple de pago: compilación sin firmar en GitHub Actions, instalación con Sideloadly.

## Estructura de carpetas

```
project.yml                  XcodeGen (no se versiona el .xcodeproj)
.github/workflows/build.yml  CI: xcodegen → archive sin firmar → DaddyFrames.ipa
INSTALAR.md                  Guía en español (Sideloadly, Windows)
docs/PLAN.md                 Este archivo
DaddyFrames/
  App/        punto de entrada SwiftUI
  Camera/     AVFoundation: sesión, captura, recorte, guardado (Fase 1)
  Models/     tipos compartidos (ratios, flash, capacidades)
  Views/      SwiftUI: visor, barras, overlays
  Resources/  Assets.xcassets (icono, color de acento)
  Develop/    (Fase 2) looks, ajustes, efectos, Core Image
  Finish/     (Fase 3) marcos y sello de fecha
  Library/    (Fase 4) SwiftData, importar/guardar/compartir
  Find/       (Fase 5) Vision: Auto Frame, Your Frame, tracking
  Poses/      (Fase 6) siluetas y categorías
```

## Fases (plan de 8 fases)

1. **SHOOT** (hecha) — visor, tap para enfocar/exponer, EV, flash, frontal/trasera, lentes y zoom, ratios, cuadrícula, RAW/ProRAW, obturación e ISO manuales.
2. **DEVELOP** (hecha, en prueba) — looks desarmables, luz, color (HSL, grading, curvas, calibración), efectos, Tone Fusion, importar RAW externos (DNG, CR2, CR3, NEF, RAF, ARW, FFF); edición no destructiva.
3. **FINISH** — marcos (Plain, White, Paper, Black, Negative, Specs con EXIF) y sello de fecha.
4. **KEEP** — librería SwiftData con cada edición sobre el original/RAW; importar, guardar, compartir.
5. **CÁMARA PRO** (nueva) — Process Zero / Foto Natural, looks en vivo en el visor, focus peaking y loupe, balance de blancos manual con presets, guías (tercios, áurea, rabatment, centro, horizonte), macro automático, histograma y zebras, lectura técnica del hardware, HUD interactivo.
6. **VIDEO** (nueva) — H.264/HEVC/ProRes hasta 4K, frame rate, shutter angle, HUD (timecode, vúmetro, batería, espacio), audio AAC/PCM y selector de micrófono, LUTs .cube en vivo y en video, 16:9 con el teléfono vertical, ocultar HUD deslizando, pestaña Media. Sin Blackmagic Cloud ni DaVinci.
7. **FIND THE SHOT** — Auto Frame / Your Frame, guía, tracking en vivo (Vision).
8. **POSES** — siluetas superpuestas por categoría.

### Transversal: Modo Fácil / Pro y ayuda (desde ahora, en todas las fases)

- **Fácil** (por defecto): lo avanzado va en automático u oculto. **Pro**: todos los controles. Se cambia en Ajustes (menú ⋯).
- Cada control lleva un botón **?** con una tarjeta corta: qué hace y cuándo usarlo.
- Aviso breve la primera vez que aparece una función (se desactiva en Ajustes).
- Todos los textos de ayuda y de interfaz están en `DaddyFrames/Resources/es.lproj/Localizable.strings`.
- Si una función no existe en el modelo del usuario, se muestra desactivada con una explicación (por ejemplo, flash en la frontal o RAW sin soporte), no se oculta en silencio.
- Nada requiere cuenta de pago. Algunas funciones dependen del modelo (ProRAW, ProRes, macro, lentes): se detectan en ejecución.

## Decisiones de Fase 1

- El sensor es 4:3; 3:4 es la captura completa. 4:5, 1:1 y 9:16 se recortan al centro en la foto procesada. El RAW se guarda completo (el recorte será un parámetro editable en fases siguientes).
- Con RAW activo se guarda la foto procesada + DNG como recurso alterno del mismo asset. El flash no aplica en captura RAW.
- App sólo vertical por ahora.
- Sin firma, sin entitlements, sin capacidades de pago.

## Decisiones de Fase 2

- Edición no destructiva: se guarda `edit.json` con parámetros (diccionario plano + curvas) junto al original en `Documents/Edits/<id>/`. Nunca se guardan píxeles editados.
- Todo el color/tono (luz, curvas, HSL, grading, calibración) se hornea en una LUT 3D de 33³ en CPU y se aplica con `CIColorCubeWithColorSpace`; los efectos usan filtros integrados de Core Image (sin kernels Metal propios).
- Los looks son sólo parámetros de partida (`FilmLooks.swift`): al elegir uno se pueden ajustar todos los controles.
- Entradas al revelado: miniatura de la última foto, importar desde Fotos, y lista de ediciones (la librería completa llega en la Fase 4).
- Tone Fusion usa `CIHighlightShadowAdjust` (local) antes de la LUT de color.
- RAW externos: `CIRAWFilter` los revela a un JPEG de alta calidad que sirve de base del revelado; el archivo RAW original se conserva junto a la edición. Se importan desde Archivos (menú ⋯).
