/// How many people to put in a row in Nearby.
///
/// [chosen] is the member's own choice: 1 is the big card, 2 and 3 are photo
/// tiles. Large text and wide screens change what fits:
///  - text at 1.3x or more cannot fit a third column, and at 1.8x or more only
///    the big card keeps names readable, so the layout moves to fewer columns
///    rather than overflow;
///  - on a wide screen (the web, a tablet) the same choice gets more columns, so
///    a tile does not grow to the size of a poster.
/// A stored value that is not 1, 2 or 3 counts as 2.
int columnsFor({
  required int chosen,
  required double width,
  required double textScale,
}) {
  var c = const [1, 2, 3].contains(chosen) ? chosen : 2;
  if (textScale >= 1.8) return 1;
  if (textScale >= 1.3 && c > 2) c = 2;
  if (c >= 2) c += width >= 900 ? 2 : (width >= 600 ? 1 : 0);
  return c;
}
