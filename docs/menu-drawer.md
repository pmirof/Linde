# Cajón de iconos (experimental)

El icono está habilitado por defecto en nuevas configuraciones; puedes cambiarlo en **Ajustes de Linde → Módulos → Cajón de iconos**. Aparece un icono de cuadrícula independiente en la barra superior de macOS, junto a los demás status items, no dentro del notch. Puedes reordenarlo con ⌘ + arrastrar, sujeto a las restricciones de macOS. El notch y el menú original de Linde no cambian.

## Arquitectura

- LindeModuleRegistry: arranque y parada idempotentes, sin dependencias entre módulos.
- MenuDrawerModule: propietario del NSStatusItem, NSPopover, configuración, monitores y operaciones.
- DrawerScanner: descubrimiento de AXExtrasMenuBar y AXPress, fuera del hilo principal.
- DrawerVisibility27: backend privado experimental aislado. No se activa automáticamente.
- MenuDrawerView: cuadrícula de SwiftUI alojada en un popover de AppKit. Utiliza iconos de aplicación, no capturas del status item.

En macOS 14–26 el separador puede ocultar los elementos a su izquierda. La cuadrícula todavía muestra todos los elementos detectados. En macOS 27 la selección se guarda por bundle de terceros; la API privada de MenuBarAgent puede ocultar otros extras de Apple e impedir el acceso al Centro de notificaciones. Por ello la operación exige confirmación, restaura al pulsar un elemento externo de la barra o abrir un icono del cajón, al cambiar la lista de procesos o perder el permiso, al desactivar el módulo o salir. No se reaplica automáticamente. No se garantiza compatibilidad con todos los procesos o versiones. El permiso de Accesibilidad es necesario. No se solicita captura de pantalla.

## Validación pendiente en un Mac

1. Compilar con scripts/build-app.sh. Probar macOS 14–26 y 27 por separado.
2. Activar/desactivar varias veces; comprobar que desaparecen el icono, el popover y separador y se restaura la barra.
3. Probar sin permiso, concederlo y actualizar; comprobar que no se bloquea el notch.
4. En 14–26, ordenar separador con ⌘ y probar ocultación y restauración en varias pantallas.
5. En 27, seleccionar una app de terceros, confirmar, comprobar si se oculta y verificar Mostrar todos, salida y cambios de procesos. Si se altera la barra del sistema, desactivar el módulo. No utilizar el backend privado en producción sin estas pruebas.
6. Comprobar AXPress con aplicaciones diferentes, reinicio de una aplicación, notch, calendario y música.

Pendiente: iconos originales, clasificación/orden drag-and-drop dentro del cajón, restauración automática selectiva segura y atajos. El icono del módulo está habilitado por defecto en nuevas configuraciones; la ocultación experimental sigue requiriendo confirmación explícita.
