import 'package:satsuma/core/models.dart';
import 'package:satsuma/core/search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final help = Song(id: '1', title: 'Help!', artist: 'The Beatles', artistId: 'ar1', album: 'Help!', albumId: 'al1', genre: 'Rock');
  final album = Album(id: 'al1', name: 'Help!', artist: 'The Beatles', artistId: 'ar1');

  test('every word of the query has to match somewhere', () {
    expect(matchesQuery(songSearchText(help), 'beatles HELP'), isTrue);
    expect(matchesQuery(songSearchText(help), 'rock'), isTrue);
    expect(matchesQuery(songSearchText(help), 'beatles yesterday'), isFalse);
    expect(matchesQuery(albumSearchText(album), 'beatles'), isTrue);
  });

  test('albums, artists and genres match by their songs', () {
    final index = LibrarySearchIndex.of([help]);
    expect(index.album('al1', 'help'), isTrue);
    expect(index.artist('ar1', 'help'), isTrue);
    expect(index.genre('Rock', 'beatles'), isTrue);
    expect(index.artist('ar2', 'help'), isFalse);
  });
}
