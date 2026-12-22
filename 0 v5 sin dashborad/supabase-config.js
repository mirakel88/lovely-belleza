(() => {
  if (!window.supabase || !window.supabase.createClient) {
    throw new Error('No se pudo cargar la biblioteca de Supabase.');
  }

  window.lovelySupabase = window.supabase.createClient(
    'https://yhhszjfoevbwqfavlehy.supabase.co',
    'sb_publishable_4eky0ujW5Tbje8QLUY0JCw_dvIelHeD'
  );
  window.LOVELY_OWNER_USER_ID = '9f722438-4b18-4e1f-aa61-03533a85f9f8';
  window.LOVELY_APP_URL = 'https://lovely-belleza.vercel.app';
})();
