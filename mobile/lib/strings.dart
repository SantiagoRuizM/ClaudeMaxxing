// The app's own texts, in the phone's language (Spanish or English). What comes from the PC is already in the
// language chosen in ClaudeMaxxing there.
import 'package:flutter/widgets.dart';

final bool _es = WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'es';

String t(String es, String en) => _es ? es : en;

class S {
  static String get addPc => t('Agregar PC', 'Add PC');
  static String get scanTitle => t('Escanea el QR de Celular', 'Scan the QR in Phone');
  static String get scanHelp => t(
      'En el PC: ClaudeMaxxing › Celular › Mostrar el QR. El celular tiene que estar en la misma wifi que el PC, o los dos en Tailscale.',
      'On the PC: ClaudeMaxxing › Phone › Show the QR. The phone has to be on the same Wi-Fi as the PC, or both on Tailscale.');
  static String get deviceName => t('Nombre de este celular', 'Name of this phone');
  static String get defaultDeviceName => t('Mi celular', 'My phone');
  static String get pairing => t('Emparejando…', 'Pairing…');
  static String get notAQr => t('Ese QR no es de ClaudeMaxxing.', 'That QR is not from ClaudeMaxxing.');
  static String get codeRefused => t('El PC rechazó el código: muestra un QR nuevo.', 'The PC refused the code: show a new QR.');
  static String unreachable(String why) => t('No se pudo llegar al PC: $why', 'Could not reach the PC: $why');
  static String get welcome => t('Tu ClaudeMaxxing en el celular', 'Your ClaudeMaxxing on the phone');
  static String get welcomeHelp => t(
      'Ve las sesiones abiertas en tu PC, desliza para pasar de una a otra y escríbeles.',
      'See the sessions open on your PC, swipe between them and write to them.');
  static String get welcomeSound => t('Escucha en el celular lo que suena en el PC, controla la música y siléncialo.', 'Hear on the phone what plays on the PC, control the music and mute it.');
  static String get welcomePc => t('Mira sus ventanas, oscurece la pantalla, apágalo y cambia los ajustes de ClaudeMaxxing.', "See its windows, darken its screen, shut it down and change ClaudeMaxxing's settings.");
  static String get deviceNameHelp => t('Así aparece este celular en ClaudeMaxxing › Celular.', 'How this phone shows in ClaudeMaxxing › Phone.');
  static String get cameraDenied => t('La app necesita la cámara para leer el QR. Actívala en Ajustes de Android › Apps › ClaudeMaxxing › Permisos.',
      'The app needs the camera to read the QR. Turn it on in Android Settings › Apps › ClaudeMaxxing › Permissions.');
  static String get cameraFailed => t('No se pudo abrir la cámara.', 'Could not open the camera.');
  static String get sessions => t('Sesiones', 'Sessions');
  static String get sound => t('Sonido', 'Sound');
  static String get noSessions => t('Ninguna sesión abierta', 'No session open');
  static String get noSessionsHelp => t('Abre una en una carpeta de tu PC y síguela desde aquí.', 'Open one in a folder of your PC and follow it from here.');
  static String get newSession => t('Nueva sesión', 'New session');
  static String get pickFolder => t('¿En qué carpeta?', 'In which folder?');
  static String get thinking => t('Trabajando', 'Working');
  static String get speaking => t('Hablando', 'Speaking');
  static String get waiting => t('Te espera', 'Waiting for you');
  static String get idle => t('Inactiva', 'Idle');
  static String get session5h => t('Sesión de 5 h', '5-hour session');
  static String get week => t('Semana', 'Week');
  static String writeTo(String name) => t('Escribe a $name', 'Write to $name');
  static String get sending => t('Enviando', 'Sending');
  static String get notSent => t('Sin conexión con el PC: no se envió. Tu texto sigue aquí.', 'No connection to the PC: not sent. Your text is still here.');
  static String get notConfirmed => t('El PC no confirmó el mensaje. Mira si la sesión lo tiene antes de enviarlo otra vez.', 'The PC did not confirm the message. Check whether the session has it before sending it again.');
  static String get newMessages => t('Mensajes nuevos', 'New messages');
  static String get toLatest => t('Ir al final', 'Go to the latest');
  static String get more => t('Más opciones', 'More options');
  static String get details => t('Detalles', 'Details');
  static String get folder => t('Carpeta', 'Folder');
  static String get branch => t('Rama', 'Branch');
  static String get worktree => 'Worktree';
  static String get environment => t('Ambiente', 'Environment');
  static String get model => t('Modelo', 'Model');
  static String get contextUsed => t('Contexto usado', 'Context used');
  static String get promptCache => t('Caché', 'Cache');
  static String get cost => t('Costo', 'Cost');
  static String get elapsed => t('Tiempo', 'Time');
  static String get sessionGone => t('La sesión se cerró en el PC.', 'The session closed on the PC.');

  // The connection.
  static String get connecting => t('Conectando…', 'Connecting…');
  static String get connected => t('Conectado', 'Connected');
  static String get connectedAgain => t('Conectado de nuevo', 'Connected again');
  static String get reconnecting => t('Reconectando…', 'Reconnecting…');
  static String get offline => t('Sin conexión', 'Not connected');
  static String get noNetwork => t('Sin red', 'No network');
  static String get noInternet => t('Sin internet', 'No internet');
  static String get withInternet => t('Con internet', 'Has internet');
  static String get yourPhone => t('Tu celular', 'Your phone');
  static String get turnedOn => t('Encendido', 'On');
  static String get turningOn => t('Encendiendo…', 'Turning on…');
  static String get silent => t('No responde', 'No answer');
  static String get looking => t('Buscando…', 'Looking…');
  static String get unchecked => t('Sin comprobar', 'Not checked');
  static String get off => t('Apagado', 'Off');
  static String get retry => t('Reintentar ahora', 'Try again now');
  static String offlineTitle(String pc) => t('$pc no responde', '$pc does not answer');
  static String offlineHelp(String seen) => t('${seen}Puede estar suspendido, apagado o en otra red. Sigo intentando.',
      '${seen}It may be asleep, off or on another network. I keep trying.');
  static String get noNetworkTitle => t('Tu celular no tiene red', 'Your phone has no network');
  static String noNetworkHelp(String pc) => t('Activa el Wi-Fi o los datos: me conecto a $pc apenas vuelva.', 'Turn on Wi-Fi or mobile data: I connect to $pc as soon as it is back.');
  static String offlinePcHelp(String seen) => t('${seen}Tu celular y Tailscale están bien: el problema está en el PC. Puede estar suspendido, apagado, sin internet o con su Tailscale apagado. Sigo intentando.',
      '${seen}Your phone and Tailscale are fine: the problem is on the PC. It may be asleep, off, without internet or with its Tailscale off. I keep trying.');
  static String get noInternetTitle => t('Tu celular no tiene internet', 'Your phone has no internet');
  static String noInternetHelp(String pc) => t('Está conectado a una red que no llega a internet. Revisa el Wi-Fi o usa los datos: me conecto a $pc apenas vuelva.',
      'It is on a network that does not reach the internet. Check the Wi-Fi or use mobile data: I connect to $pc as soon as it is back.');
  static String get tailscaleOff => t('Tailscale apagado', 'Tailscale off');
  static String get tailscaleOffTitle => t('Tailscale está apagado en tu celular', 'Tailscale is off on your phone');
  static String tailscaleOffHelp(String pc) => t('Sin él solo llego a $pc en su misma Wi-Fi. Lo enciendo desde aquí, sin salir de la app.', 'Without it I only reach $pc on its own Wi-Fi. I can turn it on from here, without leaving the app.');
  static String get turnOnTailscale => t('Encender Tailscale', 'Turn on Tailscale');
  static String get tailscaleTurning => t('Encendiendo Tailscale…', 'Turning on Tailscale…');
  static String get tailscaleTurningHelp => t('Tarda unos segundos.', 'It takes a few seconds.');
  static String get tailscaleIsOn => t('Tailscale encendido', 'Tailscale is on');
  static String lookingFor(String pc) => t('Buscando a $pc…', 'Looking for $pc…');
  static String get tailscaleFailed => t('No pude encender Tailscale', 'Could not turn on Tailscale');
  static String get tailscaleFailedHelp => t('Ábrelo y enciéndelo ahí: puede pedirte iniciar sesión o un permiso. Me conecto solo apenas esté encendido.',
      'Open it and turn it on there: it may ask you to sign in or for a permission. I connect as soon as it is on.');
  static String get awayTitle => t('Estás con datos móviles', 'You are on mobile data');
  static String awayHelpWifi(String pc) => t('$pc solo se alcanza desde su Wi-Fi. Entro solo apenas te conectes.', '$pc is only reachable on its Wi-Fi. I connect as soon as you join it.');
  static String get openTailscale => t('Abrir Tailscale', 'Open Tailscale');
  static String offTitle(String pc) => t('$pc está apagado', '$pc is off');
  static String get offHelp => t('Lo apagaste desde aquí. Me conecto solo cuando lo enciendas.', 'You shut it down from here. I connect on my own when you turn it on.');
  static String shutdownIn(String pc, int s) => t('$pc se apaga en $s s', '$pc shuts down in $s s');
  static String get shutdownHelp => t('Se cierra todo, también las sesiones.', 'Everything closes, the sessions too.');
  static String get cancelShutdown => t('Cancelar el apagado', 'Cancel the shutdown');
  static String seen(DateTime? at, DateTime now) => at == null ? '' : t('Visto ${ago(now.difference(at))}. ', 'Seen ${ago(now.difference(at))}. ');
  static String ago(Duration d) => d.inMinutes < 1
      ? t('hace un momento', 'a moment ago')
      : d.inHours < 1
          ? t('hace ${d.inMinutes} min', '${d.inMinutes} min ago')
          : d.inDays < 1
              ? t('hace ${d.inHours} h', '${d.inHours} h ago')
              : t('hace ${d.inDays} d', '${d.inDays} d ago');
  static String get lastSeen => t('Última respuesta', 'Last answer');
  static String get route => t('Llega por', 'Reached through');
  static String get sameNetwork => t('la misma red', 'the same network');
  static String get status => t('Estado', 'Status');
  static String get myPcs => t('Mis PCs', 'My PCs');
  static String forgetAsk(String pc) => t('¿Olvidar $pc? Sus notas de voz se borran de este celular, y para volver a usarlo hay que escanear su QR otra vez.', 'Forget $pc? Its voice notes are deleted from this phone, and to use it again you scan its QR again.');
  static String get writeOffline => t('Tu texto se guarda aquí', 'Your text is kept here');

  // The PC's sound, and what the phone does when an agent speaks.
  static String get nothingPlaying => t('Nada sonando en el PC', 'Nothing playing on the PC');
  static String get nothingPlayingHelp => t('Pon música o un video en el PC y contrólalo desde aquí.', 'Play music or a video on the PC and control it from here.');
  static String get previous => t('Anterior', 'Previous');
  static String get next => t('Siguiente', 'Next');
  static String get listenHere => t('Escuchar aquí', 'Listen here');
  static String get listenHereOff => t('El sonido del PC en tu celular', "The PC's sound on your phone");
  static String get listenLive => t('En vivo', 'Live');
  static String get listenLiveData => t('En vivo · comprimido', 'Live · compressed');
  static String get mutePc => t('Silenciar el PC', 'Mute the PC');
  static String get mutePcOn => t('Altavoces apagados', 'Speakers off');
  static String get mutePcOff => t('Altavoces encendidos', 'Speakers on');
  static String get listenNote => t('Usa unos 690 MB por hora en Wi-Fi y 58 MB en datos móviles. Los botones de tus audífonos controlan la música del PC, y silenciarlo no corta lo que oyes aquí.',
      'Uses about 690 MB an hour on Wi-Fi and 58 MB on mobile data. The buttons on your headphones control the music on the PC, and muting it does not cut what you hear here.');
  static String listeningTo(String pc) => t('Escuchando $pc', 'Listening to $pc');
  static String get stopListening => t('Dejar de escuchar', 'Stop listening');
  static String get whenSpeaks => t('Cuando un agente termine', 'When an agent finishes');
  static String get alertOff => t('Nada', 'Nothing');
  static String get alertRing => t('Llamarme', 'Call me');
  static String get alertSpeak => t('Decirlo', 'Say it');
  static String get alertOffHelp => t('El celular no suena cuando un agente termina.', 'The phone stays quiet when an agent finishes.');
  static String get alertRingHelp => t('El celular suena como una llamada: contesta y te lee lo que dijo.', 'The phone rings like a call: answer and it reads you what it said.');
  static String get alertSpeakHelp => t('El celular dice en voz alta lo mismo que el agente dijo en el PC.', 'The phone says aloud what the agent said on the PC.');
  static String get voices => t('Voz y música', 'Voice and music');
  static String get pcSound => t('Música y altavoces', 'Music and speakers');

  // The PC tab.
  static String get windows => t('Ver ventanas', 'See windows');
  static String get darken => t('Oscurecer', 'Darken');
  static String get lighten => t('Encender pantalla', 'Screen on');
  static String get shutDown => t('Apagar', 'Shut down');
  static String shutDownAsk(String pc) => t('¿Apagar $pc? Se cierra todo lo abierto, también las sesiones de Claude Code. Tienes un minuto para cancelarlo.',
      'Shut down $pc? Everything open closes, the Claude Code sessions too. You have a minute to cancel it.');
  static String get power => t('Energía', 'Power');
  static String get groupPlan => t('Plan', 'Plan');
  static String get groupWork => t('Trabajo', 'Work');
  static String get groupDevices => t('Equipos', 'Devices');
  static String get groupSettings => t('Ajustes', 'Settings');
  static String get noAnswer => t('El PC no respondió. Inténtalo otra vez.', 'The PC did not answer. Try again.');
  static String get nothingHere => t('Nada por aquí todavía.', 'Nothing here yet.');
  static String get forget => t('Olvidar este PC', 'Forget this PC');
  static String get revoked => t('Este celular ya no está emparejado: escanea el QR otra vez.', 'This phone is no longer paired: scan the QR again.');
  static String get cannotWrite => t('Esta sesión no recibe mensajes: ábrela de nuevo desde el menú del PC.',
      'This session does not take messages: open it again from the PC\'s menu.');
  static String get emptyChat => t('Todavía no hay mensajes.', 'No messages yet.');

  static String get attach => t('Adjuntar', 'Attach');
  static String get camera => t('Cámara', 'Camera');
  static String get gallery => t('Galería', 'Gallery');
  static String get cropImage => t('Recortar', 'Crop');
  static String get document => t('Documento', 'Document');
  static String get audio => t('Audio', 'Audio');
  static String get removeAttachment => t('Quitar el adjunto', 'Remove the attachment');
  static String get stopTurn => t('Parar', 'Stop');
  static String get stopped => t('Detenido', 'Stopped');
  static String get cancel => t('Cancelar', 'Cancel');
  static String get delete => t('Borrar', 'Delete');
  static String get play => t('Reproducir', 'Play');
  static String get pause => t('Pausar', 'Pause');
  static String get voiceNotes => t('Audios', 'Voice notes');
  static String get noVoiceNotes => t(
      'Aquí quedan los audios de la voz de tus sesiones. Se guardan en el celular apenas el PC los dice y se borran al cerrar la sesión.',
      'The voice notes of your sessions land here. They are saved on the phone as soon as the PC says them and deleted when the session closes.');
  static String get deleteVoiceNote => t('¿Borrar este audio del celular?', 'Delete this voice note from the phone?');
  static String get yes => t('Sí', 'Yes');
  static String get chatStyle => t('Estilo del chat', 'Chat style');
  static String get textSize => t('Tamaño del texto', 'Text size');
  static String get smallerText => t('Letra más pequeña', 'Smaller text');
  static String get largerText => t('Letra más grande', 'Larger text');
  static String get pinchHint => t('También puedes pellizcar el chat para agrandar o reducir la letra.', 'You can also pinch the chat to make the text larger or smaller.');
  static String get colors => t('Colores', 'Colors');
  static String get today => t('Hoy', 'Today');
  static String get yesterday => t('Ayer', 'Yesterday');
  static String toolRuns(int n) => t('$n herramientas', '$n tools');
  static String get previewTheirs => t('Listo: los **tests** pasan. ¿Sigo con la siguiente tarea?', 'Done: the **tests** pass. Shall I go on with the next task?');
  static String get previewMine => t('Sí, dale', 'Yes, go ahead');
  static String get send => t('Enviar', 'Send');
  static String get attachmentTooLarge => t('El archivo supera el límite de 25 MB.', 'The file exceeds the 25 MB limit.');
  static String attachmentError(Object error) => t('No se pudo adjuntar el archivo: $error', 'Could not attach the file: $error');
  static String get dictate => t('Dictar mensaje', 'Dictate message');
  static String get stopDictation => t('Detener dictado', 'Stop dictation');
  static String get dictationError => t('El dictado no está disponible o se interrumpió.', 'Dictation is unavailable or was interrupted.');
  static String notificationTitle(String pc) => 'ClaudeMaxxing · $pc';
  static String get notificationChannel => t('Sesiones del PC', 'PC sessions');
  static String notificationState(String state) => switch (state) {
    'thinking' => t('trabajando', 'working'),
    'speaking' => t('hablando', 'speaking'),
    _ => t('esperando', 'waiting'),
  };
  static String updateAvailable(String v) => t(
      'ClaudeMaxxing $v está disponible. Descárgalo y ábrelo: se instala encima, sin perder el emparejamiento.',
      'ClaudeMaxxing $v is available. Download and open it: it installs over this one and stays paired.');
  static String get closeSession => t('Terminar la sesión', 'End the session');
  static String closeSessionAsk(String name) => t('¿Terminar la sesión $name? Se cierra su ventana en el PC.', 'End the session $name? Its window closes on the PC.');
  static String get updateLater => t('Después', 'Later');
  static String get updateDownload => t('Descargar', 'Download');
  static String get updateFailed => t('No se pudo abrir la descarga.', 'Could not open the download.');
  static String get listenEnded => t('Dejé de escuchar el PC.', 'Stopped listening to the PC.');
  static String get ringChannel => t('Llamadas de los agentes', "Agents' calls");
  static String get ringText => t('Terminó y habló en el PC', 'Finished and spoke on the PC');
  static String ringTitle(String name) => t('$name te llama', '$name is calling');
  static String get answer => t('Contestar', 'Answer');
  static String get decline => t('Rechazar', 'Decline');
  static String get dictateTitle => t('Te escucho', 'Listening to you');
  static String get dictateFailed => t('Falló el dictado, y no envié nada.', 'Dictation failed, and I sent nothing.');
  static String get dictateSending => t('Enviando.', 'Sending.');
  static String get dictateHeardNothing => t('No te oí, y no envié nada.', "I didn't hear you, and sent nothing.");
  static String get dictateNotSent => t('No lo envié.', "I didn't send it.");
  static String get dictateLost => t('Perdí la conexión con el PC. Mira si se envió antes de repetirlo.', 'I lost the PC. Check whether it was sent before repeating it.');
  static String dictateSent(String name) => t('Enviado a $name.', 'Sent to $name.');
  static String dictateOpened(String name) => t('Abrí una sesión nueva en $name.', 'I opened a new session in $name.');
  static String dictateConfirm(String name, String text) => t('WhatsApp para $name: $text. Pausa para enviarlo, siguiente para decirlo de nuevo.',
      'WhatsApp to $name: $text. Pause to send it, next to say it again.');
  static String get callTitle => t('Llamada', 'Call');
  static String get callSession => t('Llamar a esta sesión', 'Call this session');
  static String get backToCall => t('Volver a la llamada', 'Back to the call');
  static String get callChannel => t('Llamada con una sesión', 'Call with a session');
  static String get callFailed => t('No se pudo llamar: la app necesita permiso de micrófono.', 'Could not call: the app needs the microphone permission.');
  static String get callNoVoice => t('No se pudo llamar: revisa la voz (texto a voz) de Android en tu idioma.', "Could not call: check Android's text-to-speech voice for your language.");
  static String get callStarting => t('Conectando…', 'Connecting…');
  static String get callEnded => t('Llamada terminada', 'Call ended');
  static String get callSpeaking => t('Hablando…', 'Speaking…');
  static String get callListening => t('Te escucho…', 'Listening…');
  static String get callSending => t('Enviando…', 'Sending…');
  static String get callPaused => t('En pausa por otra llamada', 'Paused by another call');
  static String get callWorking => t('Trabajando. Te aviso al terminar.', "Working. I'll tell you when it's done.");
  static String get callReady => t('Toca para hablar', 'Tap to talk');
  static String get callDecide => t('Espera tu respuesta', 'Waiting for your answer');
  static String get callHowToAccept => t('Dos toques para aceptar, tres para responder.', 'Two taps to accept, three to answer.');
  static String get callGestures => t('Audífonos: dos toques aceptan (o hablas, si no hay propuesta), tres para hablar.', 'Headphones: two taps accept (or talk, with no proposal), three to talk.');
  static String get callHeardNothing => t('No te oí. Toca tres veces cuando quieras hablar.', "I didn't hear you. Tap three times when you want to talk.");
  static String get callHearingFailed => t('Falló el dictado y no envié nada. Toca tres veces para repetirlo.', 'Dictation failed and I sent nothing. Tap three times to say it again.');
  static String get callAccepted => t('Aceptada. Te aviso al terminar.', "Accepted. I'll tell you when it's done.");
  static String get callResent => t('Enviado.', 'Sent.');
  static String get callNotSent => t('Sin conexión: no se envió. Dos toques para reintentar.', 'No connection: not sent. Two taps to retry.');
  static String get callOffline => t('Perdí la conexión con el PC. Sigo intentando.', "I lost the PC. I'll keep trying.");
  static String get callBack => t('Volvió la conexión con el PC.', 'The PC is back.');
  static String get callResumed => t('Sigo aquí. Toca tres veces para hablar.', "I'm still here. Tap three times to talk.");
  static String get callSessionClosed => t('La sesión se cerró o cambió. Cuelgo.', 'The session closed or changed. Hanging up.');
  static String get callStillWaiting => t('Sigue sin terminar. Si espera un permiso, ese se aprueba en el PC.', 'Not done yet. If it is waiting for a permission, that is approved on the PC.');
  static String get accept => t('Aceptar', 'Accept');
  static String get talk => t('Hablar', 'Talk');
  static String get doneTalking => t('Ya terminé', "I'm done");
  static String get hangUp => t('Colgar', 'Hang up');
  static String get you => t('Tú', 'You');
  static String get youHeadset => t('Tú · micrófono de los audífonos', 'You · headphones microphone');
  static String callWith(String name) => t('En llamada con $name', 'On a call with $name');
  static String callHello(String name) => t('Con $name. Te escucho.', 'With $name. Go ahead.');
  static String callSent(String text) => t('Te oí: $text. Enviado.', 'I heard: $text. Sent.');
  static String callRefused(String why) => t('No se envió. $why', 'Not sent. $why');
  static String get refresh => t('Actualizar', 'Refresh');
  static String get openWith => t('Abrir con…', 'Open with…');
  static String get noAppForFile => t('Ninguna app del celular abre este archivo.', 'No app on the phone opens this file.');
}
