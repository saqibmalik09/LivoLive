class GlobalFlyingMessage {
  const GlobalFlyingMessage({
    required this.id,
    required this.username,
    required this.content,
    this.userId,
    this.avatarUrl,
    this.roomId,
    this.imageUrl,
    this.svgaUrl,
  });

  final String id;
  final String? userId;
  final String username;
  final String content;
  final String? avatarUrl;
  final String? roomId;
  final String? imageUrl;
  final String? svgaUrl;

  factory GlobalFlyingMessage.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim().isNotEmpty == true
        ? json['id'].toString()
        : (json['event_id']?.toString() ?? '');
    return GlobalFlyingMessage(
      id: id,
      userId: json['user_id']?.toString(),
      username: (json['username']?.toString().trim().isNotEmpty == true)
          ? json['username'].toString().trim()
          : 'Host',
      content: json['content']?.toString().trim() ?? '',
      avatarUrl: _nullable(
        json['avatar_url'] ?? json['avatar'] ?? json['sender_avatar'],
      ),
      roomId: _nullable(json['room_id']),
      imageUrl: _nullable(json['image_url']),
      svgaUrl: _nullable(json['svga_url']),
    );
  }

  static String? _nullable(Object? raw) {
    final value = raw?.toString().trim() ?? '';
    return value.isEmpty ? null : value;
  }
}
