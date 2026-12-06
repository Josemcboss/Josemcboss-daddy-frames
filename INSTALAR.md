# Instalar Daddy Frames en tu iPhone (desde Windows)

La app se compila sin firmar en GitHub Actions y la firmas tú mismo con Sideloadly usando tu Apple ID gratis. No necesitas Mac ni cuenta de desarrollador de pago.

## 1. Descargar el .ipa

1. Abre el repositorio en GitHub y entra a la pestaña **Actions**.
2. Elige la última ejecución verde (✅) de **Build IPA**.
3. Abajo, en **Artifacts**, descarga **DaddyFrames-ipa** (es un .zip).
4. Descomprime el .zip: dentro está **DaddyFrames.ipa**.

Si prefieres versiones fijas, entra a **Releases**: cada tag `v*` (por ejemplo `v0.1.0`) publica el .ipa ahí.

## 2. Instalar con Sideloadly

1. Instala **iTunes** y **iCloud** desde el sitio de Apple (no la versión de Microsoft Store), para que Windows reconozca tu iPhone.
2. Descarga e instala **Sideloadly** desde sideloadly.io.
3. Conecta el iPhone por cable y toca **Confiar en este ordenador** en el teléfono.
4. Abre Sideloadly, arrastra **DaddyFrames.ipa** a la ventana.
5. Escribe tu **Apple ID** gratis y pulsa **Start**. Te pedirá la contraseña (si tienes verificación en dos pasos, usa tu código o una contraseña de app).
6. Espera a que diga **Done**.

## 3. Activar el Modo Desarrollador (iOS 16 o superior)

1. En el iPhone: **Ajustes → Privacidad y seguridad → Modo de desarrollador** (aparece después de instalar la app con Sideloadly).
2. Actívalo y pulsa **Reiniciar**.
3. Al volver a encender, confirma **Activar** e ingresa tu código.

## 4. Confiar en el perfil

1. **Ajustes → General → VPN y gestión de dispositivos**.
2. Toca tu Apple ID bajo **Aplicación de desarrollador** y pulsa **Confiar**.
3. Abre **Daddy Frames** y acepta el permiso de cámara y fotos.

## 5. Renovar cada 7 días

Con Apple ID gratis, la app caduca a los **7 días**. Para renovarla, conecta el iPhone y vuelve a instalar el mismo .ipa (o uno nuevo) con Sideloadly: no pierdes los datos. Sideloadly también tiene la opción **Auto-refresh** si dejas el programa abierto con el iPhone en la misma red Wi-Fi.

Límites de cuenta gratis: máximo 3 apps activas a la vez y 10 App IDs nuevos por semana.

## Problemas comunes

- **"Sideloadly no detecta mi iPhone"**: reinstala iTunes desde apple.com, usa otro cable/puerto y desbloquea el teléfono.
- **La app se cierra al abrirla**: falta confiar en el perfil (paso 4) o el Modo Desarrollador (paso 3).
- **Error de Apple ID**: genera una contraseña específica de app en appleid.apple.com e inténtalo de nuevo.
