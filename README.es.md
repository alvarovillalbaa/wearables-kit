# Wearables Kit

[English](README.md) · [Laboratorio local](web/demo.html)

Paquetes reutilizables para apps de reloj, una pizarra de visionOS y diarios con captura voluntaria. El repositorio conserva los límites de los módulos originales. Cada aplicación es dueña de sus datos, permisos, pantallas y decisiones de negocio.

| Producto | Qué se comparte | Dónde empezar |
| --- | --- | --- |
| AgentHubCore | Modelos, cliente y preparación de acciones | [Swift Package](packages/apple-core/Package.swift) |
| AgentHubWidgetModel y AgentHubUI | Estado del widget y etiqueta de estado | [Fuentes Apple](packages/apple-core/Sources) |
| BoardCore | Geometría, historial, validación, documentos y exportación SVG | [Swift Package](packages/board-core/Package.swift) |
| Wear OS | Tipos de datos Run y DailyCount de Kotlin | [WearModels.kt](packages/wear-core/src/main/kotlin/dev/watchagents/wear/WearModels.kt) |
| Gafas Meta | Registro, permiso de cámara, foto, cancelación, puente de WebKit y generador de tres aplicaciones iOS | [Guía del contenedor](ios/README.md) |

## Consumir componentes

El [manifiesto raíz](Package.swift) permite abrir este directorio como paquete Swift 6 e importar solo el producto elegido. Se pueden usar también los manifiestos anidados para conservar los destinos de despliegue de cada proyecto. Esta declaración apunta al directorio hermano del kit.

```swift
// En dependencies del paquete consumidor
.package(path: "../wearables-kit")

// En dependencies del target que utiliza la pizarra
.product(name: "BoardCore", package: "wearables-kit")
```

Tras publicar el repositorio puedes sustituir la dependencia local por una URL de Git con una revisión exacta. Para Android, añade el directorio `packages/wear-core/src/main/kotlin` al conjunto de fuentes Kotlin o usa el parche del consumidor. El SDK de Meta solo se resuelve en el proyecto iOS generado. Usar BoardCore o AgentHubCore no lo descarga.

## Un único lugar para cada implementación

[La migración](migration/README.md) contiene el inventario de archivos originales, sus revisiones y dos cambios reversibles para Smart Agents y Spatial Whiteboard. El modo local apunta a la carpeta hermana. La variante para revisión en GitHub fija un único commit mediante un submódulo. Al aplicar los cambios se quitan las copias compiladas por los consumidores y se conservan las rutas que usan las apps. Los diffs conservan el contenido retirado para poder deshacer la migración. Los diffs no participan en la compilación.

El servidor de agentes, la inscripción, la firma de las apps, la interfaz de la pizarra y la integración del sistema de documentos siguen en sus repositorios de origen. Se conserva el código de identidad que ya forma parte de AgentHubCore. No se mueve ningún dato de usuario ni clave.

## Usar la cámara

Abre `web/demo.html` para ensayar una captura de prueba sin hardware. En producción, carga solo [bridge.js](web/bridge.js) antes de tu aplicación. El contenedor solicita confirmación nativa antes de abrir la cámara.

```js
const bridge = window.WearablesBridge.create("workbench")
const photo = await bridge.photo("pieza-2")
console.log(photo.kind, photo.occurredAt)
```

Llama a `bridge.cancel()` al cambiar de borrador, proyecto o paso y comprueba la identidad tras decodificar la foto. Usa únicamente identificadores opacos para el contexto. Presenta la foto para revisión y pide al usuario que la guarde. El [contrato v1](web/README.md) mantiene los eventos de captura, error e inferencia. Las respuestas sin correlación se descartan. Actualiza el HTML y el host juntos.

## Comprobar la extracción

Con Python 3.11+ y Git, desde este directorio:

```sh
python3 -B -m unittest discover -s tests -v
python3 -B migration/migrate.py audit
node --test tests/bridge.test.cjs
```

Para los dos consumidores sigue el ensayo específico de migración. Con los diarios autónomos construidos en carpetas hermanas puedes ejecutar `python3 ios/prepare.py`. Ejecuta `swift test` con el entorno de Apple adecuado antes de integrar. Los controles de estructura y contenido de Python no son una compilación nativa.

## Distribución

El código del kit usa [MIT](LICENSE). Se conservan las licencias de los paquetes y sus titulares. El SDK de Meta es una dependencia externa sujeta a sus condiciones. Los HTML de cada app se copian al generar los proyectos y quedan fuera de Git.
