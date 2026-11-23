/// Supabase project settings used by the app.
///
/// The URL and anon key are public by design: they ship inside every app
/// build, and the database is protected by row-level security and the
/// FastAPI backend (which holds the secret service key — never put that here).
/// Override per environment with:
///   --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
abstract final class Env {
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://cksecyodwozopupdabon.supabase.co',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNrc2VjeW9kd296b3B1cGRhYm9uIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTI0ODEzMjEsImV4cCI6MjEwODA1NzMyMX0.1JFEOCHs85MtQAZ1jMH9_CMYwGS4bJtlzJwj53XDGpA',
  );
}
