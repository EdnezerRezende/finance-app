import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/group.dart';
import '../models/group_member.dart';
import '../services/supabase_service.dart';

class GroupProvider with ChangeNotifier {
  final SupabaseClient _supabase = Supabase.instance.client;
  
  List<Group> _userGroups = [];
  Group? _selectedGroup;
  List<GroupMember> _groupMembers = [];
  List<Map<String, dynamic>> _pendingInvites = [];
  bool _isLoading = false;
  String? _error;

  // Getters
  List<Group> get userGroups => _userGroups;
  Group? get selectedGroup => _selectedGroup;
  List<GroupMember> get groupMembers => _groupMembers;
  /// Convites recebidos: group_id, group_name, invited_by.
  List<Map<String, dynamic>> get pendingInvites => _pendingInvites;
  bool get isLoading => _isLoading;
  String? get error => _error;
  String? get selectedGroupId => _selectedGroup?.id;

  // Inicialização - carrega grupos do usuário
  Future<void> initialize() async {
    await loadUserGroups();
    if (_userGroups.isNotEmpty && _selectedGroup == null) {
      _selectedGroup = _userGroups.first;
      notifyListeners();
    }
  }

  // Carrega todos os grupos do usuário atual
  Future<void> loadUserGroups() async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final response = await SupabaseService.getUserGroups();
      
      _userGroups = response.map((item) {
        final groupData = item['groups'] as Map<String, dynamic>;
        // Adicionar member_count ao groupData
        groupData['member_count'] = item['member_count'] ?? 0;
        groupData['is_owner'] = groupData['created_by'] == _supabase.auth.currentUser?.id;
        return Group.fromJson(groupData);
      }).toList();
      _pendingInvites = List<Map<String, dynamic>>.from(await _supabase.rpc('my_group_invites'));

    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Seleciona um grupo específico
  void selectGroup(dynamic group) {
    if (group is Group) {
      _selectedGroup = group;
    } else if (group is String) {
      _selectedGroup = _userGroups.firstWhere(
        (g) => g.id == group,
        orElse: () => _userGroups.isNotEmpty ? _userGroups.first : throw Exception('Group not found'),
      );
    }
    notifyListeners();
  }

  // Cria um novo grupo
  Future<Group?> createGroup(String name, String description) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final userId = _supabase.auth.currentUser?.id;
      if (userId == null) throw Exception('Usuário não autenticado');

      // Criar o grupo
      final groupResponse = await _supabase
          .from('groups')
          .insert({
            'name': name,
            'description': description,
            'created_by': userId,
          })
          .select()
          .single();

      final newGroup = Group.fromJson(groupResponse);

      // Adicionar o criador como admin do grupo
      final userEmail = _supabase.auth.currentUser?.email;
      await _supabase
          .from('group_members')
          .insert({
            'group_id': newGroup.id,
            'user_id': userId,
            'role': 'admin',
            'status': 'active',
            'user_email': userEmail,
          });

      // Atualizar lista local
      _userGroups.add(newGroup);
      
      // Se é o primeiro grupo, selecionar automaticamente
      if (_selectedGroup == null) {
        _selectedGroup = newGroup;
      }

      notifyListeners();
      return newGroup;

    } catch (e) {
      _error = e.toString();
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Carrega membros de um grupo específico
  Future<void> loadGroupMembers(String groupId) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      final response = await SupabaseService.getGroupMembers(groupId);
      _groupMembers = (response as List).map((json) {
        return GroupMember.fromJson(json);
      }).toList();

    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Convida pelo e-mail; o banco valida a permissão e cria a notificação.
  Future<void> inviteUser(String groupId, String userEmail) async {
    await _supabase.rpc('invite_to_group', params: {'p_group_id': groupId, 'p_email': userEmail});
    await loadGroupMembers(groupId);
  }

  // Remove um membro do grupo
  Future<bool> removeMemberFromGroup(String groupId, String userId) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      await _supabase
          .from('group_members')
          .delete()
          .eq('group_id', groupId)
          .eq('user_id', userId);

      // Recarregar membros
      await loadGroupMembers(groupId);
      return true;

    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Atualiza o papel de um membro
  Future<bool> updateMemberRole(String groupId, String userId, String newRole) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      await _supabase
          .from('group_members')
          .update({'role': newRole})
          .eq('group_id', groupId)
          .eq('user_id', userId);

      // Recarregar membros
      await loadGroupMembers(groupId);
      return true;

    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Verifica se o usuário atual é admin do grupo selecionado
  bool get isCurrentUserAdmin {
    if (_selectedGroup == null) return false;
    
    final currentUserId = _supabase.auth.currentUser?.id;
    if (currentUserId == null) return false;

    return _groupMembers.any((member) => 
        member.userId == currentUserId && 
        member.groupId == _selectedGroup!.id && 
        member.isAdmin);
  }

  // Obtém membros de um grupo específico
  List<GroupMember> getGroupMembers(String groupId) {
    return _groupMembers.where((member) => member.groupId == groupId).toList();
  }

  // Responde a um convite recebido
  Future<void> respondToInvite(String groupId, bool accept) async {
    await _supabase.rpc('respond_to_group_invite', params: {'p_group_id': groupId, 'p_accept': accept});
    await loadUserGroups();
    if (_selectedGroup == null && _userGroups.isNotEmpty) selectGroup(_userGroups.first);
  }

  // Exclui um grupo
  Future<void> deleteGroup(String groupId) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      await _supabase
          .from('groups')
          .delete()
          .eq('id', groupId);

      // Remover da lista local
      _userGroups.removeWhere((group) => group.id == groupId);
      
      // Se era o grupo selecionado, selecionar outro
      if (_selectedGroup?.id == groupId) {
        _selectedGroup = _userGroups.isNotEmpty ? _userGroups.first : null;
      }

    } catch (e) {
      _error = e.toString();
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Limpa dados ao fazer logout
  void clearData() {
    _userGroups.clear();
    _selectedGroup = null;
    _groupMembers.clear();
    _pendingInvites = [];
    _isLoading = false;
    _error = null;
    notifyListeners();
  }
}
