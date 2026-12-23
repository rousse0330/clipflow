# Guía de publicación en App Store y Google Play

> **Nota importante sobre políticas de YouTube, Apple y Google:**
> Tanto **Apple App Store** (Guía 5.2.3 — Derechos de autor / servicios de terceros) como **Google Play** (Abuso de dispositivos y redes / Términos de YouTube) **rechazan** apps cuya función principal sea descargar videos arbitrarios de YouTube sin autorización del titular.
>
> Para que tu app pueda ser aprobada en ambas tiendas, asegúrate de cumplir estos requisitos:
> 1. **Enfoque en contenido autorizado**: Permite recortar contenido propio o licenciado (por ejemplo, integrando OAuth de YouTube Studio / subida directa de archivos del usuario como opción complementaria).
> 2. **Cumplimiento legal visible**: Incluye Términos de Servicio, Política de Privacidad, mecanismo de reporte DMCA y la confirmación de derechos que ya está integrada en `ClipEditorScreen`.
> 3. **Sin promesas de "descargar YouTube gratis"**: Usa un posicionamiento de editor de clips para creadores en el nombre, subtítulo y capturas de la ficha.
> 4. **HTTPS obligatorio en producción**: Antes de publicar en tiendas, desactiva `android:usesCleartextTraffic="true"` en `AndroidManifest.xml` y usa una URL `https://` para tu backend.

---

## Checklist técnico — Google Play (Android)

1. **Application ID único**: Cambia `com.clipflow.clipflow` en `mobile/android/app/build.gradle.kts` por tu dominio real (ej. `com.tudominio.clipflow`).
2. **Firma de release**:
   ```bash
   keytool -genkey -v -keystore ~/clipflow-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
   Configura `mobile/android/key.properties` y referencia la firma en `build.gradle.kts`.
3. **Generar App Bundle (.aab)**:
   ```bash
   cd mobile
   flutter build appbundle --release
   ```
4. **Ícono y splash screen**: Añade ícono adaptativo 1024×1024 (puedes usar `flutter_launcher_icons` y `flutter_native_splash`).
5. **Seguridad de datos y permisos**: Declara `INTERNET` y almacenamiento de galería (exportación de clips creados por el usuario).
6. **Subir a Google Play Console**: Prueba primero en *Prueba interna* → *Prueba cerrada* → *Producción*.

---

## Checklist técnico — App Store (iOS)

1. **macOS + Xcode**: Necesitas una Mac (o usar Codemagic / GitHub Actions con runner `macos-latest`) con una cuenta activa del **Apple Developer Program** (US$99/año).
2. **Bundle Identifier único**: Abre `mobile/ios/Runner.xcworkspace` en Xcode y cambia `PRODUCT_BUNDLE_IDENTIFIER` por el tuyo.
3. **Permisos ya configurados en `Info.plist`**:
   - `NSPhotoLibraryAddUsageDescription`
   - `NSPhotoLibraryUsageDescription`
   - `NSAppTransportSecurity` (actualmente `NSAllowsLocalNetworking` para desarrollo local; mantenlo sin `NSAllowsArbitraryLoads`).
4. **Compilar y subir a TestFlight**:
   ```bash
   cd mobile
   flutter build ipa --release
   ```
   Sube el archivo `.ipa` con **Transporter** o desde Xcode Organizer → *Distribute App* → *App Store Connect*.
5. **Privacidad en App Store Connect**: Completa el formulario de *App Privacy*, agrega tu URL de Política de Privacidad y una cuenta/enlace de prueba para el equipo de revisión de Apple.

---

## Backend en producción

Despliega `backend/` con HTTPS (Railway, Render, Fly.io, DigitalOcean o un VPS con Caddy/Nginx):

```bash
cd backend
cp .env.example .env
# Define CLIPFLOW_API_KEY con una clave segura
docker compose up -d --build
```

Luego en la app móvil → **Ajustes**, configura la URL `https://tu-servidor.com` y la clave `X-API-Key`.
