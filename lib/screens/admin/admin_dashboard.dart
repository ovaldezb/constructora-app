import 'package:flutter/material.dart';
import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/stats_header.dart';
import '../../widgets/motion.dart';
import 'location_management_screen.dart';
import 'employee_management_screen.dart';
import 'tool_management_screen.dart';
import 'product_inventory_screen.dart';
import 'vehicle_management_screen.dart';
import 'reports_screen.dart';
import 'user_management_screen.dart';

class AdminDashboard extends StatefulWidget {
  /// [api] solo se sustituye en pruebas.
  const AdminDashboard({super.key, this.api});

  final ApiService? api;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  int _refresh = 0;

  /// Abre un módulo y, al regresar, actualiza los indicadores.
  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(() => _refresh++);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async => setState(() => _refresh++),
      child: ListView(
        children: [
          StatsHeader(
            api: widget.api,
            showEmployees: true,
            refreshToken: _refresh,
            onToolsTap: () => _open(const ToolManagementScreen()),
            onEmployeesTap: () => _open(const EmployeeManagementScreen()),
            onProductsTap: () => _open(const ProductInventoryScreen()),
          ),
          _grid(context),
        ],
      ),
    );
  }

  Widget _grid(BuildContext context) {
    return GridView.extent(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      maxCrossAxisExtent: 200,
      padding: const EdgeInsets.all(16.0),
      crossAxisSpacing: 16.0,
      mainAxisSpacing: 16.0,
      childAspectRatio: 1.0, 
      children: _staggered([
        _AdminCard(
          title: 'Empleados',
          icon: Icons.people,
          color: AppColors.cardEmpleados,
          onTap: () => _open(const EmployeeManagementScreen()),
        ),
        _AdminCard(
          title: 'Locaciones',
          icon: Icons.place,
          color: AppColors.cardLocaciones,
          onTap: () => _open(const LocationManagementScreen()),
        ),
        _AdminCard(
          title: 'Herramientas',
          icon: Icons.build,
          color: AppColors.cardHerramientas,
          onTap: () => _open(const ToolManagementScreen()),
        ),
        _AdminCard(
          title: 'Inventario',
          icon: Icons.inventory,
          color: AppColors.cardInventario,
          onTap: () => _open(const ProductInventoryScreen()),
        ),
        _AdminCard(
          title: 'Vehículos',
          icon: Icons.directions_car,
          color: AppColors.cardVehiculos,
          onTap: () => _open(const VehicleManagementScreen()),
        ),
        _AdminCard(
          title: 'Reportes',
          icon: Icons.analytics,
          color: AppColors.cardReportes,
          onTap: () => _open(const ReportsScreen()),
        ),
        _AdminCard(
          title: 'Usuarios',
          icon: Icons.manage_accounts,
          color: AppColors.cardUsuarios,
          onTap: () => _open(const UserManagementScreen()),
        ),
      ]),
    );
  }

  /// Las tarjetas entran escalonadas, una tras otra.
  List<Widget> _staggered(List<Widget> cards) => [
        for (final (i, c) in cards.indexed)
          FadeSlideIn(
            delay: FadeSlideIn.stagger(i + 1, stepMs: 55),
            offset: const Offset(0, 0.12),
            scale: 0.96,
            child: c,
          ),
      ];
}

class _AdminCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _AdminCard({
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PressScale(
      child: Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Ícono en círculo con degradado y anillo del color del módulo.
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [color.withValues(alpha: 0.10), color.withValues(alpha: 0.26)],
                  ),
                  border: Border.all(color: color.withValues(alpha: 0.35)),
                ),
                child: Icon(icon, color: color, size: 30),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
