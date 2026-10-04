/// Tipi di classificazione opzionale per errori specifici.
enum FailureKind {
  localPollingTimeout,
}

/// Rappresenta un errore standard nell'applicazione.
class Failure {
  final String message;
  final dynamic originalError;
  final FailureKind? kind;

  Failure(
    this.message, {
    this.originalError,
    this.kind,
  });

  @override
  String toString() => 'Failure: $message';
}

/// Utility per gestire il risultato di un'operazione che può fallire.
/// Utilizzato dai servizi per restituire dati o errori in modo tipizzato.
class Result<T> {
  final T? data;
  final Failure? failure;

  Result._({this.data, this.failure});

  factory Result.success(T data) => Result._(data: data);
  factory Result.error(String message, [dynamic originalError]) => 
      Result._(failure: Failure(message, originalError: originalError));

  bool get isSuccess => failure == null;
  bool get isError => failure != null;
  T? get value => data;

  /// Esegue una funzione in base al risultato.
  R fold<R>({
    required R Function(T data) onSuccess,
    required R Function(Failure failure) onError,
  }) {
    if (isSuccess) {
      return onSuccess(data as T);
    } else {
      return onError(failure!);
    }
  }
}
