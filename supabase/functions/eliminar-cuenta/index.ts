import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};

function jsonResponse(status: number, body: Record<string, string>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' }
  });
}

Deno.serve(async request => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }
  if (request.method !== 'POST') {
    return jsonResponse(405, { error: 'Método no permitido.' });
  }

  const authorization = request.headers.get('Authorization') || '';
  const accessToken = authorization.startsWith('Bearer ')
    ? authorization.slice('Bearer '.length).trim()
    : '';
  if (!accessToken) {
    return jsonResponse(401, { error: 'Se requiere una sesión válida.' });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    console.error('Faltan las variables de entorno requeridas para eliminar cuentas.');
    return jsonResponse(500, { error: 'La función no está configurada correctamente.' });
  }

  let requestBody: unknown;
  try {
    requestBody = await request.json();
  } catch {
    return jsonResponse(400, { error: 'La solicitud no contiene los datos requeridos.' });
  }
  if (
    !requestBody ||
    typeof requestBody !== 'object' ||
    !('password' in requestBody) ||
    typeof requestBody.password !== 'string' ||
    requestBody.password.length === 0
  ) {
    return jsonResponse(400, { error: 'Se requiere la contraseña actual.' });
  }

  try {
    const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false }
    });
    const { data: userData, error: userError } =
      await supabaseAdmin.auth.getUser(accessToken);
    if (userError || !userData.user) {
      return jsonResponse(401, { error: 'La sesión no es válida o ha caducado.' });
    }
    if (!userData.user.email) {
      return jsonResponse(400, { error: 'La cuenta no tiene un correo válido.' });
    }

    const supabaseAuth = createClient(supabaseUrl, anonKey, {
      auth: { autoRefreshToken: false, persistSession: false }
    });
    const { error: passwordError } = await supabaseAuth.auth.signInWithPassword({
      email: userData.user.email,
      password: requestBody.password
    });
    if (passwordError) {
      if (passwordError.code !== 'invalid_credentials') {
        console.error('No se pudo verificar la contraseña para eliminar la cuenta:', passwordError);
        return jsonResponse(500, { error: 'No se pudo verificar la contraseña actual.' });
      }
      return jsonResponse(401, { error: 'La contraseña actual no es correcta.' });
    }

    const { error: deletionError } =
      await supabaseAdmin.auth.admin.deleteUser(userData.user.id);
    if (deletionError) {
      console.error('No se pudo eliminar la cuenta autenticada:', deletionError);
      return jsonResponse(500, { error: 'No se pudo eliminar la cuenta.' });
    }

    return jsonResponse(200, { message: 'Cuenta eliminada.' });
  } catch (error) {
    console.error('Error inesperado al eliminar la cuenta:', error);
    return jsonResponse(500, { error: 'No se pudo eliminar la cuenta.' });
  }
});
