class Result<T> {
  final T? value;
  final String? error;
  final bool ok;

  const Result._(this.value, this.error) : ok = error == null;

  factory Result.success(T v) => Result._(v, null);

  factory Result.error(String e) => Result._(null, e);
}
