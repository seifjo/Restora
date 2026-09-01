library;

const kFallbackUrl = 'https://fbuksylxoilwrnmupngw.supabase.co';
const kFallbackAnonKey = 'sb_publishable_akashD-5LKonRYEGjpZL8Q_vBUrGrbS';

Future<T> withTimeout<T>(Future<T> future, {int seconds = 15}) {
  return future.timeout(
    Duration(seconds: seconds),
    onTimeout: () => throw Exception('Request timed out'),
  );
}
