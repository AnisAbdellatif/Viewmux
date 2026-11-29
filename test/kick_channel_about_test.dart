import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/kick_channel_about.dart';

void main() {
  test('socials become fixed-host links; empty ones are dropped', () {
    final about = KickChannelAbout.fromJson(
      {
        'bio': ' hi ',
        'followers_count': 3300,
        'instagram': 'Name',
        'youtube': '@Chan/../evil',
        'twitter': '',
        'discord': 'abc',
      },
      const [],
    );
    expect(about.bio, 'hi');
    expect(about.followers, 3300);
    expect(about.socials.map((s) => s.network), [
      KickSocialNetwork.instagram,
      KickSocialNetwork.youtube,
      KickSocialNetwork.discord,
    ]);
    expect(about.socials[0].url.toString(), 'https://instagram.com/Name');
    expect(about.socials[1].url.host, 'youtube.com');
    expect(about.socials[2].url.toString(), 'https://discord.gg/abc');
  });

  test('cards keep only web addresses', () {
    final card = KickChannelCard.fromJson({
      'title': 'Donate',
      'link': 'file:///etc/passwd',
      'image_url': 'https://files.kick.com/a.webp',
    });
    expect(card.link, isNull);
    expect(card.imageUrl?.host, 'files.kick.com');
  });
}
