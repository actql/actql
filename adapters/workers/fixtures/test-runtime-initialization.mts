const initialized = await fetch('https://must-not-resolve.invalid/');

export default {
  fetch() { return new Response(String(initialized.status)); },
};
