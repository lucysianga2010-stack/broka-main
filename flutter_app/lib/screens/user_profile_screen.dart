// BROKA - User Profile Screen
// Displays another user's public profile - photo, stats, listings.
// Navigate with: Navigator.pushNamed(context, '/user-profile', arguments: userId)

import 'dart:convert';
import 'package:flutter/material.dart';
import '../main.dart';
import '../models/listing.dart';
import '../services/api_service.dart';

class UserProfileScreen extends StatefulWidget {
  const UserProfileScreen({super.key});
  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  String?                  _userId;
  Map<String, dynamic>?    _profile;
  List<Listing>            _listings = [];
  bool                     _loadingProfile  = true;
  bool                     _loadingListings = true;
  bool                     _initialized     = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is String) {
      _userId = args;
    } else if (args is Map) {
      _userId = args['user_id'] as String?;
    }
    if (_userId != null) {
      _loadProfile();
      _loadListings();
    }
  }

  Future<void> _loadProfile() async {
    setState(() => _loadingProfile = true);
    try {
      final p = await ApiService.getUserProfile(_userId!);
      if (mounted) setState(() { _profile = p; _loadingProfile = false; });
    } catch (_) {
      if (mounted) setState(() => _loadingProfile = false);
    }
  }

  Future<void> _loadListings() async {
    setState(() => _loadingListings = true);
    try {
      final list = await ApiService.getListings(sellerId: _userId);
      if (mounted) setState(() { _listings = list; _loadingListings = false; });
    } catch (_) {
      if (mounted) setState(() => _loadingListings = false);
    }
  }

  String get _displayName =>
      (_profile?['nickname'] as String?)?.isNotEmpty == true
          ? _profile!['nickname'] as String
          : _profile?['name'] as String? ?? 'Broka User';

  String get _initials {
    final name = _profile?['name'] as String? ?? 'B';
    final parts = name.trim().split(' ');
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    return name.isNotEmpty ? name[0].toUpperCase() : 'B';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrokaColors.bg,
      body: CustomScrollView(slivers: [
        _buildAppBar(),
        SliverToBoxAdapter(child: _buildBody()),
      ]),
    );
  }

  Widget _buildAppBar() => SliverAppBar(
    backgroundColor: BrokaColors.bgMid,
    pinned: true,
    expandedHeight: 0,
    leading: GestureDetector(
      onTap: () => Navigator.pop(context),
      child: Container(
        margin: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: BrokaColors.bgCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: BrokaColors.border),
        ),
        child: const Icon(Icons.arrow_back_ios_new_rounded,
            color: BrokaColors.textMid, size: 16),
      ),
    ),
    title: Text(_loadingProfile ? 'Profile' : _displayName,
        style: const TextStyle(color: BrokaColors.textHigh,
            fontSize: 16, fontWeight: FontWeight.w800)),
  );

  Widget _buildBody() {
    if (_loadingProfile) {
      return const SizedBox(
        height: 300,
        child: Center(child: CircularProgressIndicator(
            color: BrokaColors.neonPurple)),
      );
    }
    if (_profile == null) {
      return const SizedBox(
        height: 300,
        child: Center(child: Text('User not found.',
            style: TextStyle(color: BrokaColors.textMid))),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _buildHeroSection(),
      _buildStatsRow(),
      const SizedBox(height: 20),
      _buildSectionLabel('LISTINGS'),
      _buildListingsGrid(),
      const SizedBox(height: 40),
    ]);
  }

  // ── Hero ──────────────────────────────────────────────────────────────────

  Widget _buildHeroSection() {
    final photo    = _profile?['profile_photo'] as String?;
    final verified = _profile?['is_verified'] as bool? ?? false;
    final location = _profile?['location_name'] as String? ?? 'Kenya';
    final distKm   = _profile?['distance_km'];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0F0830), BrokaColors.bg],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Column(children: [
        // Avatar
        Container(
          width: 96, height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [BrokaColors.gradStart, BrokaColors.gradMid],
            ),
            boxShadow: const [BrokaColors.glowPurple],
            border: Border.all(color: BrokaColors.neonPurple.withOpacity(0.5),
                width: 2),
          ),
          child: ClipOval(
            child: photo != null && photo.isNotEmpty
                ? Image.memory(base64Decode(photo), fit: BoxFit.cover)
                : Center(
                    child: Text(_initials,
                        style: const TextStyle(color: Colors.white,
                            fontSize: 32, fontWeight: FontWeight.w800)),
                  ),
          ),
        ),
        const SizedBox(height: 14),

        // Name
        Text(_displayName,
            style: const TextStyle(color: BrokaColors.textHigh,
                fontSize: 22, fontWeight: FontWeight.w800)),

        if ((_profile?['name'] as String?) != _displayName) ...[
          const SizedBox(height: 2),
          Text(_profile?['name'] as String? ?? '',
              style: const TextStyle(color: BrokaColors.textMid, fontSize: 13)),
        ],

        const SizedBox(height: 8),

        // Location + distance
        Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.location_on_rounded,
              size: 13, color: BrokaColors.neonBlue),
          const SizedBox(width: 4),
          Text(location,
              style: const TextStyle(color: BrokaColors.textMid, fontSize: 13)),
          if (distKm != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: BrokaColors.neonBlue.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: BrokaColors.neonBlue.withOpacity(0.3)),
              ),
              child: Text('${distKm} km away',
                  style: const TextStyle(color: BrokaColors.neonBlue,
                      fontSize: 11, fontWeight: FontWeight.w700)),
            ),
          ],
        ]),

        const SizedBox(height: 10),

        // Badges
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (verified)
            _badge('✓ Verified', BrokaColors.neonGreen),
          if (verified) const SizedBox(width: 8),
          _badge('⭐ ${(_profile?['rating'] as num?)?.toStringAsFixed(1) ?? '5.0'}',
              BrokaColors.gold),
          const SizedBox(width: 8),
          _badge('${_profile?['completed_deals'] ?? 0} deals',
              BrokaColors.neonPurple),
        ]),

        const SizedBox(height: 16),

        // Message button - navigates to negotiate only if they have a listing
        if (_userId != ApiService.currentUserId)
          GestureDetector(
            onTap: () {
              if (_listings.isNotEmpty) {
                Navigator.pushNamed(context, '/negotiate',
                    arguments: {'listing': _listings.first, 'role': 'buyer'});
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('This user has no active listings.')),
                );
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [BrokaColors.gradStart, BrokaColors.gradMid]),
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [BrokaColors.glowPurple],
              ),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.handshake_outlined, color: Colors.white, size: 18),
                SizedBox(width: 8),
                Text('Start Negotiation',
                    style: TextStyle(color: Colors.white,
                        fontWeight: FontWeight.w700, fontSize: 14)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _badge(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withOpacity(0.1),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withOpacity(0.4)),
    ),
    child: Text(label,
        style: TextStyle(color: color, fontSize: 11,
            fontWeight: FontWeight.w700)),
  );

  // ── Stats ──────────────────────────────────────────────────────────────────

  Widget _buildStatsRow() => Container(
    margin: const EdgeInsets.symmetric(horizontal: 16),
    padding: const EdgeInsets.symmetric(vertical: 16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: BrokaColors.cardGradColors,
          begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: BrokaColors.border),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _stat('${_listings.length}', 'Listings'),
        _divider(),
        _stat(
            '${_profile?['completed_deals'] ?? 0}', 'Deals'),
        _divider(),
        _stat(
            '${(_profile?['rating'] as num?)?.toStringAsFixed(1) ?? '5.0'}★',
            'Rating'),
      ],
    ),
  );

  Widget _stat(String value, String label) => Column(children: [
    Text(value, style: const TextStyle(color: BrokaColors.textHigh,
        fontSize: 18, fontWeight: FontWeight.w800)),
    const SizedBox(height: 2),
    Text(label, style: const TextStyle(color: BrokaColors.textMid,
        fontSize: 11)),
  ]);

  Widget _divider() =>
      Container(width: 1, height: 32, color: BrokaColors.border);

  // ── Listings grid ──────────────────────────────────────────────────────────

  Widget _buildSectionLabel(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    child: Text(label,
        style: const TextStyle(color: BrokaColors.textLow, fontSize: 10,
            fontWeight: FontWeight.w700, letterSpacing: 1.2)),
  );

  Widget _buildListingsGrid() {
    if (_loadingListings) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(
            color: BrokaColors.neonPurple)),
      );
    }
    if (_listings.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(children: [
            const Icon(Icons.store_outlined, color: BrokaColors.textLow, size: 36),
            const SizedBox(height: 8),
            const Text('No active listings',
                style: TextStyle(color: BrokaColors.textMid)),
          ]),
        ),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.75,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
      ),
      itemCount: _listings.length,
      itemBuilder: (_, i) => _ListingCard(
        listing: _listings[i],
        onTap: () => Navigator.pushNamed(context, '/product',
            arguments: _listings[i]),
      ),
    );
  }
}

// ── Listing Card ──────────────────────────────────────────────────────────────

class _ListingCard extends StatelessWidget {
  final Listing listing;
  final VoidCallback onTap;
  const _ListingCard({required this.listing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: BrokaColors.cardGradColors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: BrokaColors.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Thumbnail
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(13)),
              child: Container(
                width: double.infinity,
                color: BrokaColors.bgCard,
                child: _buildThumb(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(listing.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: BrokaColors.textHigh,
                      fontSize: 13, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(listing.formattedPrice,
                  style: const TextStyle(color: BrokaColors.neonPurple,
                      fontSize: 12, fontWeight: FontWeight.w800)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _buildThumb() {
    final photos = listing.verifiedPhotos;
    if (photos != null && photos.isNotEmpty) {
      final first = photos.split(',').first.trim();
      if (first.isNotEmpty) {
        try {
          return Image.memory(base64Decode(first), fit: BoxFit.cover);
        } catch (_) {
          return Image.network(first, fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _placeholder());
        }
      }
    }
    return _placeholder();
  }

  Widget _placeholder() => Center(
    child: Text(listing.emoji,
        style: const TextStyle(fontSize: 36)),
  );
}
