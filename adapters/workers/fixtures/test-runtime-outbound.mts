export default {
  async fetch() {
    const denied = await fetch('https://must-not-resolve.invalid/');
    return Response.json({process: typeof process, Buffer: typeof Buffer, status: denied.status});
  },
};
