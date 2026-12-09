/// A mutation may have reached the server, but its result could not be verified.
class UnconfirmedWrite extends StateError {
  UnconfirmedWrite(super.message);
}
