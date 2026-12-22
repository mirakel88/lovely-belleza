(() => {
  function abrirAviso(mensaje, esConfirmacion) {
    return new Promise(resolve => {
      const dialogo = document.createElement('dialog');
      dialogo.className = 'aviso-dialog';
      dialogo.setAttribute('aria-labelledby', 'tituloAviso');
      dialogo.setAttribute('aria-describedby', 'mensajeAviso');

      const contenido = document.createElement('div');
      contenido.className = 'estado-contenido';

      const titulo = document.createElement('h1');
      titulo.id = 'tituloAviso';
      titulo.textContent = 'LOVELY';

      const texto = document.createElement('p');
      texto.id = 'mensajeAviso';
      texto.className = 'mensaje-estado';
      texto.textContent = mensaje;

      const acciones = document.createElement('div');
      acciones.className = 'acciones-estado';

      function cerrar(resultado) {
        dialogo.close(resultado ? 'confirmar' : 'cancelar');
      }

      if (esConfirmacion) {
        const cancelar = document.createElement('button');
        cancelar.type = 'button';
        cancelar.className = 'boton-reserva-secundario';
        cancelar.textContent = 'Volver';
        cancelar.autofocus = true;
        cancelar.addEventListener('click', () => cerrar(false));
        acciones.appendChild(cancelar);
      }

      const aceptar = document.createElement('button');
      aceptar.type = 'button';
      aceptar.className = 'agendar boton-estado';
      aceptar.textContent = esConfirmacion ? 'Sí, cancelar cita' : 'Entendido';
      aceptar.addEventListener('click', () => cerrar(true));
      acciones.appendChild(aceptar);

      contenido.append(titulo, texto, acciones);
      dialogo.appendChild(contenido);
      dialogo.addEventListener('close', () => {
        resolve(dialogo.returnValue === 'confirmar');
        dialogo.remove();
      }, { once: true });
      document.body.appendChild(dialogo);
      dialogo.showModal();
    });
  }

  window.mostrarAviso = mensaje => abrirAviso(mensaje, false);
  window.confirmarAviso = mensaje => abrirAviso(mensaje, true);
})();
