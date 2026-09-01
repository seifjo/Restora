/// ISIS MARKET — Result Type
///
/// A functional error-handling wrapper. Every use-case and repository
/// returns [Result<T>] instead of throwing. The UI can pattern-match on
/// [Success] or [Failure] without try/catch scattered everywhere.
library;

import 'package:isis_market/core/errors/app_exception.dart';

/// Represents the outcome of an operation that may fail.
sealed class Result<T> {
  const Result();

  /// Creates a successful result.
  const factory Result.success(T data) = Success<T>;

  /// Creates a failure result.
  const factory Result.failure(AppException exception) = Failure<T>;

  /// Pattern-match on success or failure.
  R when<R>({
    required R Function(T data) success,
    required R Function(AppException exception) failure,
  });

  /// Returns the data if success, or null if failure.
  T? get dataOrNull;

  /// Returns the exception if failure, or null if success.
  AppException? get exceptionOrNull;

  /// Returns true if this is a success.
  bool get isSuccess;

  /// Returns true if this is a failure.
  bool get isFailure;

  /// Map the success value.
  Result<R> map<R>(R Function(T data) transform);

  /// FlatMap the success value.
  Result<R> flatMap<R>(Result<R> Function(T data) transform);
}

/// Successful result carrying [data].
class Success<T> extends Result<T> {
  const Success(this.data);
  final T data;

  @override
  R when<R>({
    required R Function(T data) success,
    required R Function(AppException exception) failure,
  }) =>
      success(data);

  @override
  T? get dataOrNull => data;

  @override
  AppException? get exceptionOrNull => null;

  @override
  bool get isSuccess => true;

  @override
  bool get isFailure => false;

  @override
  Result<R> map<R>(R Function(T data) transform) =>
      Result.success(transform(data));

  @override
  Result<R> flatMap<R>(Result<R> Function(T data) transform) => transform(data);

  @override
  String toString() => 'Success($data)';
}

/// Failed result carrying an [AppException].
class Failure<T> extends Result<T> {
  const Failure(this.exception);
  final AppException exception;

  @override
  R when<R>({
    required R Function(T data) success,
    required R Function(AppException exception) failure,
  }) =>
      failure(exception);

  @override
  T? get dataOrNull => null;

  @override
  AppException? get exceptionOrNull => exception;

  @override
  bool get isSuccess => false;

  @override
  bool get isFailure => true;

  @override
  Result<R> map<R>(R Function(T data) transform) => Failure(exception);

  @override
  Result<R> flatMap<R>(Result<R> Function(T data) transform) =>
      Failure(exception);

  @override
  String toString() => 'Failure($exception)';
}
