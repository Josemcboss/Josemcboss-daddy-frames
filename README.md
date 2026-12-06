# Daddy Frames

Cámara para iPhone (SwiftUI, iOS 17+). Compilada sin firmar en GitHub Actions. Ver [INSTALAR.md](INSTALAR.md) y [docs/PLAN.md](docs/PLAN.md).

## Modos

- **Fácil** (por defecto): lo avanzado va en automático u oculto.
- **Pro**: todos los controles. Se cambia en Ajustes (menú ⋯ arriba a la derecha).
- Cada control tiene un botón **?** con su explicación. Los avisos de primer uso se pueden apagar en Ajustes.

## Funciones disponibles

**Cámara (Fase 1)**
- Visor en vivo, toque para enfocar/exponer, compensación de exposición (EV).
- Flash (apagado, automático, encendido), cámara frontal/trasera, zoom con los lentes del teléfono.
- Proporciones 3:4, 4:5, 1:1 y 9:16 y cuadrícula de tercios.
- Pro: captura RAW/ProRAW (si tu modelo lo permite) y obturación e ISO manuales.

**Revelado (Fase 2)**
- 12 looks de película como punto de partida, siempre ajustables.
- Luz: exposición, Tone Fusion (recupera sombras y altas luces a la vez), contraste, altas luces, sombras, blancos, negros, fade, temperatura y tinte.
- Color: saturación; en Pro, mezclador HSL por color, color grading (sombras/medios/altas) y calibración. Curvas RGB en Pro.
- Efectos: grano, halación, glow, light leak, rayones, polvo, motion blur y viñeta.
- Edición no destructiva: se guardan los parámetros, no los píxeles. Mantén pulsado ANTES para comparar.
- Importar fotos desde Fotos y RAW de otras cámaras desde Archivos (DNG, CR2, CR3, NEF, RAF, ARW, FFF).

**Próximamente:** marcos y fecha, librería, cámara Pro (Process Zero, looks en vivo, focus peaking, histograma...), video, Auto Frame y poses. Ver [docs/PLAN.md](docs/PLAN.md).

Los textos de la app están en `DaddyFrames/Resources/es.lproj/Localizable.strings`.
