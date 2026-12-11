<div align="center">

<img src="AppIcon.png" width="112" alt="">

# Linde

La música, el calendario, el volumen y el brillo, en el notch de tu Mac.

**[Descargar Linde](https://github.com/pmirof/Linde/releases/latest/download/Linde.dmg)**

<sub>Castellano · [Català](README.ca.md) · [English](README.en.md)</sub>

</div>

![El notch se abre y muestra la canción que suena y el próximo evento; después, un aviso de volumen y otro de concentración](docs/linde.gif)

## Qué hace

- **Música.** Muestra la portada de lo que suena en Música o Spotify. Abre el panel para ver los controles, o desliza dos dedos sobre el notch para cambiar de canción.
- **Volumen y brillo.** Sustituye los avisos de macOS por una barra de 16 tramos.
- **Calendario.** Tu próximo evento y la agenda de los siete días siguientes.
- **Concentración y batería.** Avisa al activar un modo de concentración y al conectar el cargador.

Haz clic en el notch para abrirlo, o desliza hacia abajo con dos dedos. El icono de ondas de la barra de menús también lo abre.

## Instalarla

1. Descarga [Linde.dmg](https://github.com/pmirof/Linde/releases/latest/download/Linde.dmg) y ábrelo.
2. Arrastra Linde a Aplicaciones.
3. La primera vez el Mac la bloqueará, porque aún no está verificada por Apple. Ve a **Ajustes del Sistema > Privacidad y seguridad** y pulsa **Abrir igualmente**.

Necesitas un Mac con chip de Apple y macOS 14 o posterior.

Al abrirla, Linde explica qué permisos usa y los pide solo si tú quieres. Después los encuentras en **Ajustes > Permisos**.

## Accesibilidad

Linde usa el permiso de Accesibilidad para tres cosas:

- Sustituir los avisos de volumen y brillo de macOS.
- Saber si un menú llega hasta el notch. En ese caso, el notch cerrado se encoge al ancho de la cámara. Abierto o con un aviso, el panel siempre queda en la línea del notch.
- Detectar los modos de concentración, por el icono que macOS muestra en la barra de menús. En Ajustes del Sistema, el icono de concentración debe estar en **Mostrar al activarse**.

## Compilar

```sh
bash scripts/build-app.sh
open dist/Linde.app
```

La compilación firma con tu certificado Apple Development, si existe, para que los permisos se conserven entre compilaciones. Usa Swift y las herramientas de Xcode. El brillo integrado usa la interfaz privada de macOS DisplayServices, cargada en tiempo de ejecución. Si esa interfaz no está disponible, los demás controles siguen funcionando.

## Crear el instalador

```sh
bash scripts/build-dmg.sh
```

Genera `dist/Linde-1.0.dmg`, para Macs con chip de Apple. Va firmado sin identidad de desarrollador, así que macOS bloquea la primera apertura y cada actualización vuelve a pedir los permisos. Ambas cosas se resuelven con un certificado Developer ID.

## Licencia

[MIT](LICENSE). Puedes usar y modificar Linde, siempre que conserves el aviso de autoría.
