# Cajón de iconos

El icono está habilitado por defecto en nuevas configuraciones; puedes cambiarlo en **Ajustes de Linde → Módulos → Cajón de iconos**. Aparece un icono de cuadrícula independiente en la barra superior de macOS, junto a los demás status items, no dentro del notch. Puedes reordenarlo con ⌘ + arrastrar, sujeto a las restricciones de macOS. El notch y el menú original de Linde no cambian.

## Uso

Junto al icono del cajón hay un separador `|`, que solo se ve con el cajón abierto o mientras mantienes ⌘. Todo lo que quede a su izquierda está en el cajón:

1. Mantén ⌘ con el puntero sobre la barra de menús. Si el cajón estaba cerrado, sus iconos vuelven a aparecer.
2. Arrastra un icono a la izquierda del separador para meterlo, o a su derecha para sacarlo.
3. Suelta ⌘. El cajón se cierra solo y sus iconos desaparecen de la barra.

La primera vez que se abre el cajón, una guía animada explica estos pasos. El atajo ⌃⌥C abre el cajón desde cualquier sitio (⌥⌘D lo usa macOS para el Dock).

En macOS 27 también se puede sacar un icono desde el panel, con la ✕ que aparece al pasar el puntero o con clic derecho → «Sacar del cajón». Sirve para los que no caben en la barra por el notch. La opción «Guardar aquí los iconos de apps nuevas» mete en el cajón las apps que muestran un icono por primera vez (la lista de apps vistas está en `modules.menuDrawer.seen`).

Al pulsar el icono del cajón se ven los iconos guardados; un clic abre su menú y los muestra en la barra hasta el siguiente clic fuera de ella. Un clic en el separador también cierra el cajón.

## Arquitectura

- LindeModuleRegistry: arranque y parada idempotentes, sin dependencias entre módulos.
- MenuDrawerModule: propietario del NSStatusItem, NSPopover, configuración, monitores y operaciones.
- DrawerScanner: descubrimiento de AXExtrasMenuBar y AXPress, fuera del hilo principal.
- MenuDrawerView: cuadrícula de SwiftUI alojada en un popover de AppKit. Utiliza iconos de aplicación, no capturas del status item.

Para ocultar en macOS 27 se usa la API privada MenuBarClientCore (`DrawerVisibility27`), que quita los iconos sin mandarlos al menú de desbordamiento («). Limitaciones:

- Linde debe estar instalada en `/Applications`; desde otra carpeta macOS oculta también sus iconos. Si no lo está, el panel ofrece «Mover a Aplicaciones», que la copia allí (la versión anterior va a la Papelera) y la vuelve a abrir. A otras apps instaladas fuera de `/Applications` les ocurre lo mismo.
- Se oculta la app entera, y no los iconos de Apple.
- El icono de Concentración desaparece mientras el cajón está cerrado. Mientras tanto, y dos segundos después, Linde no lo usa para detectar la Concentración, para no avisar de una activación falsa.
- macOS reordena la barra al ocultar y mostrar iconos, así que el contenido del cajón no se deduce de la posición: se guarda la lista de apps (`modules.menuDrawer.bundles`) y solo cambia al soltar un icono arrastrado con ⌘. La app se identifica con el elemento de accesibilidad bajo el puntero al empezar el arrastre, y el lado del separador donde queda decide si entra o sale.

En macOS 14–26 el separador se ensancha hasta el borde derecho del notch.

La posición se deduce de AXPosition de cada elemento de AXExtrasMenuBar, comparada con la del separador.

El permiso de Accesibilidad es necesario. No se solicita captura de pantalla.

## Validación pendiente en un Mac

1. Compilar con scripts/build-app.sh. Probar macOS 14–26 y 27 por separado.
2. Activar/desactivar varias veces; comprobar que desaparecen el icono, el popover y el separador.
3. Probar sin permiso, concederlo y actualizar; comprobar que no se bloquea el notch.
4. Probar ocultación y restauración en varias pantallas y en una sin notch.
5. Comprobar AXPress con aplicaciones diferentes, reinicio de una aplicación, notch, calendario y música.

Pendiente: orden manual dentro del cajón y atajo configurable. Descartado: iconos originales en el panel (requieren grabación de pantalla) y un indicador de Concentración en el notch (con el cajón cerrado no se puede saber de forma fiable si está activa).
