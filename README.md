# Linde

App nativa para el notch del MacBook, para macOS 14 o posterior.

Haz clic en cualquier parte del notch visible para desplegar el panel. Para cerrarlo, haz clic en la cabecera. Al pasar el cursor sobre el notch, el trackpad da un toque háptico si admite Force Touch. El icono de ondas de la barra de menús también da acceso al panel y a los ajustes.

- **Música.** Abre Música de Apple o Spotify y conéctalo desde el panel. Linde pide permiso de Automatización para leer la canción y controlar la reproducción. Con el panel cerrado, el notch muestra la portada y un indicador de reproducción. El título y el artista aparecen brevemente al iniciar la reproducción o al cambiar de canción, y también mientras dejas el cursor sobre la portada.
- **Batería.** El panel muestra el porcentaje y el estado de carga. Al conectar el cargador aparece un aviso animado.
- **Volumen y brillo.** En los ajustes de Linde, activa **Mostrar solo los avisos de Linde** y autoriza Accesibilidad cuando macOS lo pida. Al usar las teclas de una salida de audio compatible o de la pantalla integrada, se muestra el nivel junto al notch. Al desaparecer el aviso, vuelve a aparecer la canción si sigue sonando. macOS se encarga de los controles que Linde no puede ajustar.
- **Calendario.** Pulsa **Conectar Calendario** y concede acceso para ver el siguiente evento. Pulsa la tarjeta **Calendario** para consultar la agenda de los próximos siete días.
- **Concentración.** Al activar un modo de concentración, el notch muestra un aviso.

Con el cursor sobre la cabecera del notch, desliza dos dedos hacia abajo para abrirlo o hacia arriba para cerrarlo. Mientras se muestra la canción en el notch cerrado, desliza a la derecha para pasar a la siguiente pista o a la izquierda para volver a la anterior.

La primera vez que se abre, Linde explica qué permisos usa y deja elegirlos. Después se cambian en **Ajustes > Permisos**.

El engranaje permite abrir Linde al iniciar sesión, activar la apertura al pasar el cursor y desactivar el toque háptico o los gestos del trackpad.

## Accesibilidad

Linde usa el permiso de Accesibilidad para tres cosas:

- Sustituir los avisos de volumen y brillo de macOS.
- Saber si un menú llega hasta el notch. En ese caso, el notch cerrado se encoge al ancho de la cámara. Abierto o con un aviso, el panel siempre queda en la línea del notch.
- Detectar los modos de concentración, por el icono que macOS muestra en la barra de menús. En Ajustes del Sistema, el icono de concentración debe estar en **Mostrar al activarse**.

La compilación firma con tu certificado Apple Development, si existe, para que el permiso persista entre compilaciones.

## Compilar

```sh
bash scripts/build-app.sh
open dist/Linde.app
```

La compilación usa Swift y las herramientas de Xcode. El brillo integrado usa la interfaz privada de macOS DisplayServices, cargada en tiempo de ejecución. Si esa interfaz no está disponible, los demás controles siguen funcionando.

## Crear el instalador

```sh
bash scripts/build-dmg.sh
```

Genera `dist/Linde-1.0.dmg`, para Macs con chip de Apple. Va firmado sin identidad, para no publicar el correo del certificado de desarrollo. Por eso macOS bloquea la primera apertura y cada actualización vuelve a pedir los permisos. Ambas cosas se resuelven con un certificado Developer ID.
