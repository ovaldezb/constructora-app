import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/auth_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/stats_header.dart';
import '../../widgets/motion.dart';
import 'supervisor_employee_screen.dart';
import 'supervisor_tool_screen.dart';

class SupervisorDashboard extends StatefulWidget {
  const SupervisorDashboard({super.key});

  @override
  State<SupervisorDashboard> createState() => _SupervisorDashboardState();
}

class _SupervisorDashboardState extends State<SupervisorDashboard> {
  int _refresh = 0;

  /// Abre un módulo y, al regresar, actualiza los indicadores.
  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(() => _refresh++);
  }

  @override
  Widget build(BuildContext context) {
    final authService = Provider.of<AuthService>(context, listen: false);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel de Supervisor'),
        flexibleSpace: const BlueprintAppBarBackground(),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => authService.logout(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => setState(() => _refresh++),
        child: ListView(
          children: [
            StatsHeader(
              refreshToken: _refresh,
              onToolsTap: () => _open(const SupervisorToolScreen()),
            ),
            _grid(),
          ],
        ),
      ),
    );
  }

  Widget _grid() {
    return GridView.extent(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        maxCrossAxisExtent: 200,
        padding: const EdgeInsets.all(16.0),
        crossAxisSpacing: 16.0,
        mainAxisSpacing: 16.0,
        childAspectRatio: 1.0,
        children: _staggered([
          _SupervisorCard(
            title: 'Gestión de Empleados',
            icon: Icons.people,
            color: AppColors.cardEmpleados,
            onTap: () => _open(const SupervisorEmployeeScreen()),
          ),
          _SupervisorCard(
              title: 'Herramientas',
              icon: Icons.inventory_2,
              color: AppColors.cardHerramientas,
              onTap: () => _open(const SupervisorToolScreen()),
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

class _SupervisorCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _SupervisorCard({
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
