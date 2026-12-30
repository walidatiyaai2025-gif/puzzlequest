import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'session.dart';

/// Validated push deep link. The server allowlists `screen`/`kind` when
/// building the FCM data payload (Notifications::payloadData); the client
/// re-validates because a payload is not proof of anything: ids are
/// opaque references the app must re-authorize against the API.
/// Unknown/mismatched payloads fall back to the inbox, never to an
/// arbitrary route.
class PushDeepLink {
  const PushDeepLink({required this.screen,this.kind,this.ids=const{}});
  final String screen;
  final String? kind;
  final Map<String,String> ids;

  static const screens={
    'inbox','reward_claim_context','achievements','worlds_levels',
    'my_account','help_support','missions_events','friends_arena',
    'daily_challenge','village',
  };
  /// Retention kind => the only screen it may open.
  static const retentionScreens={
    'daily_ready':'daily_challenge',
    'streak_risk':'daily_challenge',
    'village_done':'village',
  };
  static const _idKeys={
    'logical_id','retention_logical_id','date_utc','streak_days',
    'scene_id','building_id','world_id','challenge_id','arena_kind',
  };
  static final _safeId=RegExp(r'^[A-Za-z0-9:_.\-]{1,128}$');
  static final _dateUtc=RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static PushDeepLink parse(Map<String,dynamic> data){
    final screen=data['screen']?.toString();
    final kind=data['kind']?.toString();
    if(screen==null||!screens.contains(screen)){
      return const PushDeepLink(screen:'inbox');
    }
    if(kind!=null&&retentionScreens[kind]!=screen){
      return const PushDeepLink(screen:'inbox');
    }
    final ids=<String,String>{};
    for(final key in _idKeys){
      final value=data[key]?.toString();
      if(value==null||value.isEmpty)continue;
      if(key=='date_utc'&&!_dateUtc.hasMatch(value))continue;
      if(key=='streak_days'&&int.tryParse(value)==null)continue;
      if(!_safeId.hasMatch(value))continue;
      ids[key]=value;
    }
    return PushDeepLink(screen:screen,kind:kind,ids:ids);
  }
}

/// FCM/APNs registration is opt-in; Inbox is still available without Push.
/// Build flag prevents accidental activation before Apple APNs and FCM IAM
/// have been configured and tested on real devices.
class PushService {
  PushService(this.session);
  final PuzzleSession session;
  static const enabledInBuild = bool.fromEnvironment('PUSH_CONFIGURED',defaultValue:false);
  static const choiceKey = 'puzzlequest.notifications.first_choice.v1';
  static const MethodChannel _native = MethodChannel('puzzlequest/notifications');

  /// Called only following an explicit player Allow tap; does not require FCM.
  static Future<bool> requestSystemPermission() async {
    try { return await _native.invokeMethod<bool>('request') ?? false; }
    on PlatformException { return false; }
    on MissingPluginException { return false; }
  }
  static Future<bool> hasSystemPermission() async {
    try { return await _native.invokeMethod<bool>('status') ?? false; }
    on PlatformException { return false; }
    on MissingPluginException { return false; }
  }
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  bool _initialMessageRead=false;
  bool _disposed=false;
  int _consentEpoch=0;
  String? _registeredBearer,_registeredToken;
  DateTime? _registeredAt;
  String? _configBearer;
  Future<bool>? _configTask;
  Future<void>? _disableTask;
  String? _consentedBearer;
  final Set<String> _seenMessages={};
  bool _acceptMessage(RemoteMessage event){
    if(_disposed||_consentedBearer==null||session.api.token!=_consentedBearer)return false;
    final id=event.messageId;
    if(id==null||id.isEmpty)return true;
    if(_seenMessages.length>=128)_seenMessages.remove(_seenMessages.first);
    return _seenMessages.add(id);
  }
  bool _current(int epoch,String? bearer)=>!_disposed&&epoch==_consentEpoch&&bearer!=null&&session.api.token==bearer;
  String registrationState = 'not_requested';

  /// Deep links from tapped (opened-app / cold-start) notifications.
  /// Foreground messages never navigate on their own. The app shell
  /// should listen and route [PushDeepLink.screen]; [pendingDeepLink]
  /// holds the latest link for a shell that subscribes after cold start.
  final StreamController<PushDeepLink> _deepLinks=
      StreamController<PushDeepLink>.broadcast();
  Stream<PushDeepLink> get deepLinks=>_deepLinks.stream;
  PushDeepLink? pendingDeepLink;
  void _emitDeepLink(Map<String,dynamic> data){
    final link=PushDeepLink.parse(data);
    pendingDeepLink=link;
    if(!_deepLinks.isClosed)_deepLinks.add(link);
  }
  void clearPendingDeepLink()=>pendingDeepLink=null;

  /// Recipient-local quiet hours [22:00, 08:00), mirroring the server
  /// (LocalSchedule::QUIET_*). The server enforces these at dispatch;
  /// the client check only avoids a redundant foreground banner.
  static bool isQuietHour(DateTime local)=>local.hour>=22||local.hour<8;
  static bool isRetentionKind(String? kind)=>
      kind!=null&&PushDeepLink.retentionScreens.containsKey(kind);

  /// FCM does not automatically display incoming messages in the foreground.
  /// Only show a local Android notification for an explicitly opted-in player.
  /// iOS uses native foreground presentation options without duplicates.
  static Future<bool> showForegroundOnAndroid({
    required String title, required String body,String? imageUrl,
    String? kind,DateTime? now,
  }) async {
    // Retention reminders are for players who are away; a banner over
    // the game they are already playing is pure nagging. Quiet hours
    // likewise suppress any foreground banner for retention kinds.
    if(isRetentionKind(kind))return false;
    if(kind!=null&&isQuietHour(now??DateTime.now()))return false;
    if(!enabledInBuild || defaultTargetPlatform!=TargetPlatform.android)return false;
    if(title.trim().isEmpty && body.trim().isEmpty)return false;
    if(!await hasSystemPermission())return false;
    try {
      return await _native.invokeMethod<bool>('showForeground',{
        'title':title.trim(),'body':body.trim(),'image_url':imageUrl,
      })??false;
    } on PlatformException {return false;}
      on MissingPluginException {return false;}
  }

  /// An OS "Allow" response is not proof that a device is registered.
  /// Only a successful authenticated POST /push/devices marks it registered.
  Future<bool> configure({required bool userConsent}) {
    if(!userConsent)return disable().then((_)=>false);
    if(_disposed)return Future.value(false);
    final disabling=_disableTask;
    if(disabling!=null)return disabling.then((_)=>configure(userConsent:true));
    final bearer=session.api.token;
    if(_configTask!=null&&_configBearer==bearer)return _configTask!;
    if(_consentedBearer!=bearer)_seenMessages.clear();
    _consentedBearer=null;
    final epoch=++_consentEpoch;_configBearer=bearer;
    late final Future<bool> task;
    task=_configure(epoch,bearer).whenComplete((){if(identical(_configTask,task))_configTask=null;});
    _configTask=task;return task;
  }
  Future<bool> _configure(int epoch,String? bearer) async {
    if(!enabledInBuild){registrationState='build_not_configured';return false;}
    if(!session.authenticated){registrationState='login_required';return false;}
    if(!await hasSystemPermission()){
      if(_current(epoch,bearer))registrationState='os_permission_missing';return false;
    }
    if(!_current(epoch,bearer))return false;
    try {
      await Firebase.initializeApp();
      if(!_current(epoch,bearer))return false;
      final messaging=FirebaseMessaging.instance;
      await messaging.setAutoInitEnabled(true);
      final settings=await messaging.requestPermission(
        alert:true,badge:true,sound:true,provisional:false);
      if(!_current(epoch,bearer))return false;
      if(settings.authorizationStatus!=AuthorizationStatus.authorized){
        registrationState='os_permission_missing';return false;
      }
      if(defaultTargetPlatform==TargetPlatform.iOS) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert:true,badge:true,sound:true);
      }
      if(!_current(epoch,bearer))return false;
      _consentedBearer=bearer;
      // Listen once while this consented session is active; never emit a
      // second local alert on iOS (where the system presents it directly).
      _openedSubscription ??= FirebaseMessaging.onMessageOpenedApp.listen((event){
        if(!_acceptMessage(event))return;
        if(event.data['screen']=='friends_arena')session.noteArenaNotification();
        _emitDeepLink(event.data);
      });
      if(!_initialMessageRead){
        _initialMessageRead=true;
        final initial=await messaging.getInitialMessage();
        if(initial!=null&&_current(epoch,bearer)&&_acceptMessage(initial)){
          if(initial.data['screen']=='friends_arena')session.noteArenaNotification();
          _emitDeepLink(initial.data);
        }
      }
      _foregroundSubscription ??= FirebaseMessaging.onMessage.listen((event){
        if(!_acceptMessage(event))return;
        if(event.data['screen']=='friends_arena'){
          session.noteArenaNotification();
          return; // Foreground invite is handled once by the app-wide dialog.
        }
        final notification=event.notification;
        if(notification==null)return;
        unawaited(showForegroundOnAndroid(
          title:notification.title??'PuzzleQuest',
          body:notification.body??'',imageUrl:event.data['image_url'],
          kind:event.data['kind']?.toString(),
        ));
      });
      final token=await messaging.getToken();
      if(!_current(epoch,bearer))return false;
      if(token==null || token.isEmpty){
        registrationState='fcm_token_unavailable';return false;
      }
      await _register(token,epoch,bearer);
      if(!_current(epoch,bearer))return false;
      registrationState='registered';
      await _tokenSubscription?.cancel();
      if(!_current(epoch,bearer))return false;
      _tokenSubscription=messaging.onTokenRefresh.listen((token){
        if(!_current(epoch,bearer))return;
        unawaited(_register(token,epoch,bearer).then((_){
          if(_current(epoch,bearer))registrationState='registered';
        }).catchError((Object _){if(_current(epoch,bearer))registrationState='registration_failed';}));
      });
      return true;
    } catch (_) {
      if(_current(epoch,bearer))registrationState='registration_failed';
      rethrow;
    }
  }
  Future<void> _register(String token,int epoch,String? bearer) async {
    if(!_current(epoch,bearer))return;
    if(_registeredBearer==bearer&&_registeredToken==token&&_registeredAt!=null&&
        DateTime.now().difference(_registeredAt!)<const Duration(minutes:15))return;
    await session.api.post('push/devices',{
      'token':token,
      'platform':defaultTargetPlatform==TargetPlatform.iOS?'ios':'android',
      'permission':true,
    });
    if(_current(epoch,bearer)){
      _registeredBearer=bearer;_registeredToken=token;_registeredAt=DateTime.now();
    }
  }
  Future<void> disable(){
    final existing=_disableTask;if(existing!=null)return existing;
    late final Future<void> task;
    task=_disable().whenComplete((){if(identical(_disableTask,task))_disableTask=null;});
    _disableTask=task;return task;
  }
  Future<void> _disable() async {
    _consentEpoch++;_consentedBearer=null;_seenMessages.clear();_configTask=null;_configBearer=null;
    pendingDeepLink=null;
    _registeredBearer=null;_registeredToken=null;_registeredAt=null;
    registrationState='consent_off';
    await _tokenSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    _openedSubscription=null;
    _tokenSubscription=null;
    _foregroundSubscription=null;
    if(!enabledInBuild)return;
    try{
      final messaging=FirebaseMessaging.instance;
      await messaging.setAutoInitEnabled(false);
      await messaging.deleteToken();
    }catch(_){ /* Server consent remains OFF independently. */ }
  }
  void dispose(){
    _disposed=true;_consentEpoch++;_consentedBearer=null;_seenMessages.clear();_configTask=null;
    pendingDeepLink=null;_deepLinks.close();
    _registeredBearer=null;_registeredToken=null;_registeredAt=null;
    _tokenSubscription?.cancel();
    _foregroundSubscription?.cancel();
    _openedSubscription?.cancel();
  }
}
