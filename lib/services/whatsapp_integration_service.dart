import 'package:supabase_flutter/supabase_flutter.dart';

class WhatsAppIntegrationService {
  static final _supabase = Supabase.instance.client;

  /// Número que recebe os comandos, definido no build. Vazio = ainda não configurado.
  static const businessNumber = String.fromEnvironment('WHATSAPP_NUMBER');

  /// O código nasce no banco e vale por 10 minutos.
  static Future<String> createIntegration(String groupId) async =>
      await _supabase.rpc('create_whatsapp_link_code', params: {'p_group_id': groupId});

  static Future<Map<String, dynamic>?> getIntegrationStatus(String groupId) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return null;

    return await _supabase
        .from('whatsapp_integrations')
        .select()
        .eq('group_id', groupId)
        .eq('user_id', userId)
        .maybeSingle();
  }

  static Future<bool> removeIntegration(String integrationId) async {
    await _supabase
        .from('whatsapp_integrations')
        .delete()
        .eq('id', integrationId);
    return true;
  }
}
