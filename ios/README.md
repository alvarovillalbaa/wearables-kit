# Wearables Kit para iPhone

Tres aplicaciones iOS comparten el mismo código Swift. Cada una tiene su propio identificador de paquete, esquema de retorno desde Meta AI y almacén web. Las gafas aportan la cámara. La interfaz se ejecuta en el iPhone.

## Preparar el proyecto

Usa un Mac con Python 3.9 o posterior, XcodeGen, Xcode 26.4 o posterior y compilador Swift 6.3 o posterior. El proyecto emplea el modo de lenguaje Swift 5 y requiere iOS 17.2 o posterior. Swift Package Manager descarga [Meta Wearables DAT 1.2.0](https://github.com/meta/meta-wearables-dat-ios/tree/1.2.0) al resolver dependencias.

Coloca los proyectos en el mismo directorio que `wearables-kit`. Genera las páginas autónomas siguiendo el README de cada proyecto si todavía faltan.

| Esquema | Recurso que se copia en la app |
| --- | --- |
| TravelCompanion | `travel-companion/dist/explorar.html` |
| RealWorldMemory | `real-world-memory/dist/memory.html` |
| Workbench | `workbench/dist/workbench.html` |

Desde el directorio que contiene los repositorios, sustituye el prefijo por el de tu organización y ejecuta estos comandos.

```sh
cd wearables-kit/ios
python3 prepare.py --prefix com.ejemplo.campo
xcodegen generate --spec project.json
open Wearables.xcodeproj
```

Para generar una sola app añade `--target Workbench` al comando de Python. Puedes repetir esa opción y pasar `--siblings /ruta/al/directorio` si los demás proyectos están en otro sitio. Repite la generación tras modificar el HTML o la configuración. Los cambios manuales en `Generated/` o `project.json` se sobrescriben.

Prueba de compilación sin firma en un Mac con el proyecto generado.

```sh
xcodebuild -project Wearables.xcodeproj -scheme Workbench \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## Verificación con las gafas

1. En Xcode selecciona el esquema y tu equipo Apple en Signing & Capabilities. Verifica los permisos de firma para Hotspot Configuration y Access WiFi Information. Instala la app en un iPhone compatible.
2. Empareja unas gafas compatibles en Meta AI y activa su modo de desarrollador. La configuración generada usa `MetaAppID=0` y desactiva la analítica opcional de DAT. Para distribuir la app configura las credenciales de cada aplicación en el [portal de Meta](https://wearables.developer.meta.com/) y los ajustes de firma correspondientes.
3. Pulsa **Vincular** y completa el regreso desde Meta AI. Pulsa **Autorizar cámara** por separado. Deniega el permiso una vez para verificar el mensaje y después concédelo.
4. Pide una foto en el proyecto. Primero cancela y comprueba que el borrador sigue igual. Repite y acepta en el diálogo nativo. La confirmación caduca a los 30 segundos. DAT abre un flujo temporal para solicitar un JPEG, con un máximo de 35 segundos. Comprueba el borrador antes de guardar. Prueba también pasar a segundo plano durante la captura y desconectar las gafas.
5. En Workbench o Real World Memory, exporta un registro de prueba y usa **Guardar en Archivos**. Verifica el JSON y vuelve a probar cancelando la hoja de compartir.

## Datos y límites

- El puente acepta mensajes del documento local empaquetado en el marco principal. Solo incorpora archivos HTML de confianza. La comprobación de `prepare.py` detecta recursos incompletos y no acredita su procedencia.
- La captura solicitada se detiene al recibir la imagen, cancelar, pasar a segundo plano o agotar el tiempo. No guarda fotos en el carrete. El receptor admite JPEG de hasta 10 MiB.
- Real World Memory puede solicitar vectores en español a Natural Language cuando el modelo está disponible en iOS. Los servicios externos de los proyectos web requieren su propia configuración y no se incluyen en el paquete local.
- Las exportaciones JSON contienen datos personales y pueden incluir imágenes. Se aceptan descargas locales iniciadas por el usuario de hasta 32 MiB con el esquema de la app. La copia temporal se elimina al cerrar la hoja de compartir o al volver a crear la vista tras una interrupción. Las copias que compartas o guardes fuera de la app se gestionan por separado.
- La persistencia depende del almacén de WKWebView y del espacio del dispositivo. Exporta antes de reinstalar la app. No hay sincronización automática entre las tres apps.
- Se ha validado la generación de recursos en Python. Quedan pendientes la compilación en Xcode, la firma y las pruebas de cámara, retorno de Meta AI, descargas y persistencia en iPhone físico.

## Comprobación reproducible

Los HTML deben incorporar la misma versión de [bridge.js](../web/bridge.js) que el contenedor. Antes de sustituir la primera página, el generador comprueba que cada HTML contiene la llamada literal a `WearablesBridge.create` de su destino (`travel`, `memory` o `workbench`). Así detecta intercambios accidentales entre los tres archivos. Cada destino registra su SHA-256 en Info.plist y el contenedor lo vuelve a calcular antes de abrirla. La revisión de la fuente y el control del proceso de compilación siguen siendo necesarios.

Desde la raíz del kit, con los tres proyectos hermanos ya compilados, ejecuta las dos comprobaciones por separado. La segunda utiliza el destino genérico del simulador y no instala un runtime.

```sh
python3 -B ios/check.py
python3 -B ios/check.py --simulator
```

Cada ejecución prepara los recursos, ejecuta XcodeGen, compila los tres esquemas sin firma en directorios temporales separados y coteja cada HTML dentro de la app con el original. No cambia certificados ni perfiles. Se necesita el SDK correspondiente. Si instalas el proyecto posteriormente, registra y valida cada app por separado.

| Destino | Identificador del puente | JSON admisible | Acceso adicional |
| --- | --- | --- | --- |
| TravelCompanion | travel | travel/v1 | Ninguno |
| RealWorldMemory | memory | memory/v1 y memory/backup-v1 | Micrófono para notas voluntarias y vectores locales |
| Workbench | workbench | workbench.v1 | Ninguno |

El contenedor admite solo descargas JSON de hasta 32 MiB iniciadas por la persona en el documento empaquetado. Comprueba el esquema antes de mostrar la hoja de compartir. Comprueba que Guardar en Archivos termina y que puedes volver a abrir la copia desde el selector del sistema. El navegador puede permitir un archivo mayor que el contenedor.

## Revisión de Meta DAT

La dependencia se mantiene en 1.2.0, publicada el 17 de diciembre de 2026 según el [historial oficial](https://github.com/meta/meta-wearables-dat-ios/blob/1.2.0/CHANGELOG.md). La revisión consultada es [e632f79](https://github.com/meta/meta-wearables-dat-ios/tree/e632f79513909cfd4e250f050fbccf0bf6392ea1). No se distribuyen los binarios. La [declaración de productos](https://github.com/meta/meta-wearables-dat-ios/blob/1.2.0/Package.swift) confirma que el SDK se resuelve en iOS. Los dos XCFramework incluyen variantes de dispositivo y simulador.

- [MWDATCore](https://github.com/meta/meta-wearables-dat-ios/blob/1.2.0/MWDATCore.xcframework/ios-arm64/MWDATCore.framework/Modules/MWDATCore.swiftmodule/arm64-apple-ios.swiftinterface) expone registro, autorización, selección y creación de una sesión. El esquema de URL es distinto por destino. Solo se tramita una devolución de Meta AI que incluya `metaWearablesAction`. La URL nunca concede permisos por sí misma.
- [MWDATCamera](https://github.com/meta/meta-wearables-dat-ios/blob/1.2.0/MWDATCamera.xcframework/ios-arm64/MWDATCamera.framework/Modules/MWDATCamera.swiftmodule/arm64-apple-ios.swiftinterface) permite añadir una cámara a una sesión iniciada, arrancar el flujo y pedir un JPEG con `capturePhoto(format:)`. Este recorrido utiliza una sesión efímera y no consume audio DAT. Se conserva la API de flujo. La API de foto independiente y Wi-Fi Aware son experimentales en esa revisión.
- La [guía del fabricante](https://github.com/meta/meta-wearables-dat-ios/blob/main/plugins/mwdat-ios/skills/getting-started/SKILL.md) explica requisitos de desarrollo y conexión. Para la prueba usa preferentemente Swift 6.4, la versión con la que se generaron las interfaces consultadas. En producción cada app necesitaría su propia inscripción y la configuración correspondiente, incluido el token de cliente. No guardes esos valores en Git.

No se conoce el modelo, firmware, cuenta, autorización regional ni la disponibilidad en Sri Lanka. No se presupone pantalla en las gafas ni órdenes de voz del sistema. Ensaya previamente con el iPhone y conserva como alternativa una foto de cámara, una imagen de archivo o una nota manual. Si una captura o el enlace se interrumpe, revisa el borrador y vuelve a solicitarla de forma voluntaria.

Consulta la [comparación de la integración con DAT](DAT.md) para distinguir la simulación web, un futuro ensayo con los mocks del SDK y la captura física. La reserva de batería del 10 % existe solo en el laboratorio web. No se aplica como umbral del dispositivo.
