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

## Fases

1. **SHOOT** — visor, tap para enfocar/exponer, EV, flash, frontal/trasera, lentes y zoom, ratios 3:4/4:5/1:1/9:16, cuadrícula, RAW/ProRAW, obturación e ISO manuales.
2. **DEVELOP** — looks de película desarmables, luz, color (HSL, grading, curvas), efectos; edición no destructiva (parámetros, no píxeles).
3. **FINISH** — marcos (Plain, White, Paper, Black, Negative, Specs con EXIF) y sello de fecha.
4. **KEEP** — librería SwiftData que guarda cada edición sobre el original/RAW; importar, guardar, compartir.
5. **FIND THE SHOT** — Auto Frame / Your Frame, guía, tracking en vivo.
6. **POSES** — siluetas superpuestas por categoría.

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
