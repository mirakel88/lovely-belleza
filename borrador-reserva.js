(() => {
  const claveToken = 'lovelyBorradorToken';
  const claveBorradorAntiguo = 'lovelyBorradorReserva';
  const formatoUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

  async function rpc(nombre, parametros) {
    const { data, error } = await window.lovelySupabase.rpc(nombre, parametros);
    if (error) throw error;
    return data;
  }

  async function crearToken() {
    const token = await rpc('crear_borrador_reserva');
    if (typeof token !== 'string' || !formatoUuid.test(token)) {
      throw new Error('El servidor no devolvió un identificador de borrador válido.');
    }
    localStorage.setItem(claveToken, token);
    return token;
  }

  async function cargar() {
    let token = localStorage.getItem(claveToken);
    if (token && !formatoUuid.test(token)) {
      localStorage.removeItem(claveToken);
      token = null;
    }
    if (!token) token = await crearToken();

    let borrador = await rpc('obtener_borrador_reserva', { p_token: token });
    if (borrador === null) {
      localStorage.removeItem(claveToken);
      token = await crearToken();
      borrador = await rpc('obtener_borrador_reserva', { p_token: token });
    }
    if (!borrador || typeof borrador !== 'object') {
      throw new Error('No se pudo recuperar el borrador de reserva.');
    }
    let datos = {
      servicios: Array.isArray(borrador.servicios) ? borrador.servicios : [],
      fecha: typeof borrador.fecha === 'string' ? borrador.fecha : '',
      hora: typeof borrador.hora === 'string' ? borrador.hora : '',
      nombre: typeof borrador.nombre === 'string' ? borrador.nombre : '',
      telefono: typeof borrador.telefono === 'string' ? borrador.telefono : ''
    };

    const borradorAntiguo = localStorage.getItem(claveBorradorAntiguo);
    if (borradorAntiguo !== null) {
      let anterior;
      try {
        anterior = JSON.parse(borradorAntiguo);
      } catch (error) {
        console.error('No se pudo leer el borrador anterior:', error);
        throw new Error('No se pudieron migrar los datos guardados anteriormente.');
      }
      const datosEnServidor = datos.servicios.length || datos.fecha || datos.hora ||
        datos.nombre || datos.telefono;
      if (!datosEnServidor && anterior && typeof anterior === 'object') {
        datos = {
          servicios: Array.isArray(anterior.servicios) ? anterior.servicios : [],
          fecha: typeof anterior.fecha === 'string' ? anterior.fecha : '',
          hora: typeof anterior.hora === 'string' ? anterior.hora : '',
          nombre: typeof anterior.nombre === 'string' ? anterior.nombre : '',
          telefono: typeof anterior.telefono === 'string' ? anterior.telefono : ''
        };
        await guardar(token, datos);
      }
      localStorage.removeItem(claveBorradorAntiguo);
    }

    return { token, borrador: datos };
  }

  async function guardar(token, borrador) {
    await rpc('guardar_borrador_reserva', {
      p_token: token,
      p_servicios: borrador.servicios,
      p_dia: borrador.fecha || null,
      p_hora: borrador.hora || null,
      p_nombre: borrador.nombre || null,
      p_telefono: borrador.telefono || null
    });
  }

  async function limpiarActual() {
    const token = localStorage.getItem(claveToken);
    if (token && formatoUuid.test(token)) {
      await rpc('limpiar_borrador_reserva', { p_token: token });
    }
    localStorage.removeItem(claveToken);
    localStorage.removeItem(claveBorradorAntiguo);
  }

  function olvidarToken() {
    localStorage.removeItem(claveToken);
  }

  window.LovelyBorradorReserva = { cargar, guardar, limpiarActual, olvidarToken };
})();
