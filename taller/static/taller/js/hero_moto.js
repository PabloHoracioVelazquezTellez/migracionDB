/**
 * Animación 2D HTML5 Canvas — Italika CESIT 4587
 * Fase 1: Trazado progresivo de carretera (Curva de Bézier cúbica)
 * Fase 2: Motocicleta 2D con física de pendiente, rotación de ruedas y telemetría
 */
class CesitMotoCanvas {
    constructor(canvasId) {
        this.canvas = document.getElementById(canvasId);
        if (!this.canvas) return;

        this.ctx = this.canvas.getContext('2d');
        this.dpr = Math.min(window.devicePixelRatio || 1, 2);

        // Estados de animación
        this.roadProgress = 0;       // 0 -> 1 (dibujo de carretera)
        this.motoProgress = -0.12;   // -0.12 -> 1.15 (recorrido de moto)
        this.wheelAngle = 0;
        this.time = 0;
        this.turboTimer = 0;
        this.particles = [];
        this.lastTimestamp = 0;

        this.resize();
        this.bindEvents();
        requestAnimationFrame((ts) => this.loop(ts));
    }

    bindEvents() {
        window.addEventListener('resize', () => this.resize());

        // Interacción: clic sobre el canvas activa turbo o reinicia el trazado
        this.canvas.addEventListener('click', () => {
            if (this.roadProgress < 1) {
                this.roadProgress = 1;
            } else {
                this.turboTimer = 1.4; // 1.4 segundos de impulso turbo
            }
        });
    }

    resize() {
        const rect = this.canvas.parentElement.getBoundingClientRect();
        this.width = Math.max(rect.width, 300);
        this.height = Math.max(rect.height, 240);

        this.canvas.width = this.width * this.dpr;
        this.canvas.height = this.height * this.dpr;
        this.ctx.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);

        // Puntos de control de la carretera (curva panorámica)
        const w = this.width;
        const h = this.height;
        this.p0 = { x: -20, y: h * 0.78 };
        this.p1 = { x: w * 0.30, y: h * 0.84 };
        this.p2 = { x: w * 0.62, y: h * 0.34 };
        this.p3 = { x: w + 25, y: h * 0.46 };
    }

    resetAnimation() {
        this.roadProgress = 0;
        this.motoProgress = -0.12;
        this.particles = [];
        this.turboTimer = 0;
    }

    // Evaluación de punto sobre curva de Bézier cúbica B(t)
    getPointAt(t) {
        const u = 1 - t;
        const tt = t * t;
        const uu = u * u;
        const uuu = uu * u;
        const ttt = tt * t;

        return {
            x: uuu * this.p0.x + 3 * uu * t * this.p1.x + 3 * u * tt * this.p2.x + ttt * this.p3.x,
            y: uuu * this.p0.y + 3 * uu * t * this.p1.y + 3 * u * tt * this.p2.y + ttt * this.p3.y
        };
    }

    // Derivada B'(t) para obtener el ángulo exacto de inclinación de la moto
    getAngleAt(t) {
        const u = 1 - t;
        const dx = 3 * u * u * (this.p1.x - this.p0.x)
                 + 6 * u * t * (this.p2.x - this.p1.x)
                 + 3 * t * t * (this.p3.x - this.p2.x);
        const dy = 3 * u * u * (this.p1.y - this.p0.y)
                 + 6 * u * t * (this.p2.y - this.p1.y)
                 + 3 * t * t * (this.p3.y - this.p2.y);
        return Math.atan2(dy, dx);
    }

    drawBackgroundGrid() {
        const ctx = this.ctx;
        const w = this.width;
        const h = this.height;

        // Fondo oscuro asfalto/telemetría
        const bgGrad = ctx.createLinearGradient(0, 0, 0, h);
        bgGrad.addColorStop(0, '#080e1a');
        bgGrad.addColorStop(1, '#111c33');
        ctx.fillStyle = bgGrad;
        ctx.fillRect(0, 0, w, h);

        // Cuadrícula técnica CAD sutil
        ctx.strokeStyle = 'rgba(56, 189, 248, 0.06)';
        ctx.lineWidth = 1;
        const step = 28;
        for (let x = 0; x < w; x += step) {
            ctx.beginPath();
            ctx.moveTo(x, 0);
            ctx.lineTo(x, h);
            ctx.stroke();
        }
        for (let y = 0; y < h; y += step) {
            ctx.beginPath();
            ctx.moveTo(0, y);
            ctx.lineTo(w, y);
            ctx.stroke();
        }

        // Silueta minimalista de horizonte / montañas al fondo
        ctx.fillStyle = 'rgba(15, 23, 42, 0.75)';
        ctx.beginPath();
        ctx.moveTo(0, h);
        ctx.lineTo(0, h * 0.52);
        ctx.lineTo(w * 0.18, h * 0.36);
        ctx.lineTo(w * 0.38, h * 0.48);
        ctx.lineTo(w * 0.65, h * 0.24);
        ctx.lineTo(w * 0.88, h * 0.35);
        ctx.lineTo(w, h * 0.28);
        ctx.lineTo(w, h);
        ctx.closePath();
        ctx.fill();
    }

    drawRoad() {
        if (this.roadProgress <= 0) return;

        const ctx = this.ctx;
        const steps = 110;
        const maxStep = Math.max(2, Math.floor(steps * this.roadProgress));
        const pts = [];

        for (let i = 0; i <= maxStep; i++) {
            const t = (i / steps);
            pts.push(this.getPointAt(t));
        }

        const tracePolyline = () => {
            ctx.beginPath();
            ctx.moveTo(pts[0].x, pts[0].y);
            for (let i = 1; i < pts.length; i++) {
                ctx.lineTo(pts[i].x, pts[i].y);
            }
        };

        ctx.save();
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';

        // 1. Resplandor exterior azul eléctrico
        tracePolyline();
        ctx.strokeStyle = 'rgba(56, 189, 248, 0.20)';
        ctx.lineWidth = 46;
        ctx.stroke();

        // 2. Acotamiento / borde de pista
        tracePolyline();
        ctx.strokeStyle = '#334155';
        ctx.lineWidth = 36;
        ctx.stroke();

        // 3. Carpeta asfáltica
        tracePolyline();
        ctx.strokeStyle = '#0f172a';
        ctx.lineWidth = 28;
        ctx.stroke();

        // 4. Línea central discontinua
        tracePolyline();
        ctx.strokeStyle = '#facc15';
        ctx.lineWidth = 2.5;
        ctx.setLineDash([14, 12]);
        ctx.lineDashOffset = -this.time * 45; // Efecto sutil de flujo
        ctx.stroke();
        ctx.setLineDash([]);

        // 5. Puntero láser mientras se está dibujando la carretera
        if (this.roadProgress < 1) {
            const tip = pts[pts.length - 1];
            ctx.fillStyle = '#38bdf8';
            ctx.beginPath();
            ctx.arc(tip.x, tip.y, 5.5, 0, Math.PI * 2);
            ctx.fill();

            ctx.strokeStyle = 'rgba(56, 189, 248, 0.6)';
            ctx.lineWidth = 2;
            ctx.beginPath();
            ctx.arc(tip.x, tip.y, 11 + Math.sin(this.time * 12) * 3, 0, Math.PI * 2);
            ctx.stroke();
        }

        ctx.restore();
    }

    spawnParticles(x, y, angle, isTurbo) {
        if (Math.random() > (isTurbo ? 0.15 : 0.45)) return;
        const spread = (Math.random() - 0.5) * 0.35;
        const speed = (isTurbo ? 150 : 85) + Math.random() * 50;
        this.particles.push({
            x: x - Math.cos(angle) * 28,
            y: y - Math.sin(angle) * 28 - 6,
            vx: -Math.cos(angle + spread) * speed,
            vy: -Math.sin(angle + spread) * speed - 8,
            life: 1,
            size: isTurbo ? 3.5 : 2.2,
            color: isTurbo ? '#38bdf8' : '#94a3b8'
        });
    }

    updateAndDrawParticles(dt) {
        const ctx = this.ctx;
        for (let i = this.particles.length - 1; i >= 0; i--) {
            const p = this.particles[i];
            p.x += p.vx * dt;
            p.y += p.vy * dt;
            p.life -= dt * 2.2;

            if (p.life <= 0) {
                this.particles.splice(i, 1);
                continue;
            }
            ctx.fillStyle = p.color;
            ctx.globalAlpha = Math.max(0, p.life * 0.7);
            ctx.beginPath();
            ctx.arc(p.x, p.y, p.size * p.life, 0, Math.PI * 2);
            ctx.fill();
        }
        ctx.globalAlpha = 1;
    }

    drawWheel(ctx, cx, cy, radius) {
        ctx.save();
        ctx.translate(cx, cy);
        ctx.rotate(this.wheelAngle);

        // Neumático
        ctx.beginPath();
        ctx.arc(0, 0, radius, 0, Math.PI * 2);
        ctx.fillStyle = '#090d16';
        ctx.fill();
        ctx.lineWidth = 3.5;
        ctx.strokeStyle = '#1e293b';
        ctx.stroke();

        // Rin deportivo
        ctx.beginPath();
        ctx.arc(0, 0, radius * 0.64, 0, Math.PI * 2);
        ctx.strokeStyle = '#e11d48';
        ctx.lineWidth = 2;
        ctx.stroke();

        // Rayos del rin
        ctx.strokeStyle = '#cbd5e1';
        ctx.lineWidth = 1.5;
        for (let i = 0; i < 5; i++) {
            const a = (i * Math.PI * 2) / 5;
            ctx.beginPath();
            ctx.moveTo(0, 0);
            ctx.lineTo(Math.cos(a) * radius * 0.62, Math.sin(a) * radius * 0.62);
            ctx.stroke();
        }

        // Disco de freno y eje
        ctx.beginPath();
        ctx.arc(0, 0, radius * 0.34, 0, Math.PI * 2);
        ctx.fillStyle = '#64748b';
        ctx.fill();

        ctx.restore();
    }

    drawMotorcycle(x, y, angle) {
        const ctx = this.ctx;
        const isTurbo = this.turboTimer > 0;
        const wheelRadius = 13;
        const bounce = Math.sin(this.time * (isTurbo ? 26 : 16)) * 1.1;

        this.spawnParticles(x, y, angle, isTurbo);

        ctx.save();
        ctx.translate(x, y);
        ctx.rotate(angle);

        // Sombra sobre el asfalto
        ctx.fillStyle = 'rgba(0, 0, 0, 0.45)';
        ctx.beginPath();
        ctx.ellipse(0, -1, 34, 5, 0, 0, Math.PI * 2);
        ctx.fill();

        // Haz de luz LED delantero (cono volumétrico)
        const beamGrad = ctx.createLinearGradient(28, -22, 135, -10);
        beamGrad.addColorStop(0, 'rgba(224, 242, 254, 0.55)');
        beamGrad.addColorStop(1, 'rgba(56, 189, 248, 0)');
        ctx.fillStyle = beamGrad;
        ctx.beginPath();
        ctx.moveTo(28, -23 + bounce);
        ctx.lineTo(135, -38);
        ctx.lineTo(135, 2);
        ctx.lineTo(28, -17 + bounce);
        ctx.closePath();
        ctx.fill();

        // Ruedas trasera (-22) y delantera (+22)
        this.drawWheel(ctx, -22, -wheelRadius, wheelRadius);
        this.drawWheel(ctx, 22, -wheelRadius, wheelRadius);

        // Suspensión y chasis (con leve rebote)
        ctx.translate(0, bounce);

        // Basculante trasero y horquilla delantera
        ctx.strokeStyle = '#94a3b8';
        ctx.lineWidth = 3;
        ctx.beginPath();
        ctx.moveTo(-22, -wheelRadius);
        ctx.lineTo(-4, -15);
        ctx.moveTo(22, -wheelRadius);
        ctx.lineTo(12, -31);
        ctx.stroke();

        // Escape deportivo
        ctx.fillStyle = '#475569';
        ctx.beginPath();
        ctx.moveTo(-6, -12);
        ctx.lineTo(-27, -17);
        ctx.lineTo(-26, -12);
        ctx.lineTo(-5, -8);
        ctx.closePath();
        ctx.fill();

        // Llama azul si está en modo turbo
        if (isTurbo) {
            ctx.fillStyle = '#38bdf8';
            ctx.beginPath();
            ctx.moveTo(-27, -16);
            ctx.lineTo(-39 - Math.random() * 8, -14.5);
            ctx.lineTo(-27, -12.5);
            ctx.closePath();
            ctx.fill();
        }

        // Motor y quilla inferior
        ctx.fillStyle = '#1e293b';
        ctx.beginPath();
        ctx.moveTo(-10, -11);
        ctx.lineTo(10, -11);
        ctx.lineTo(14, -22);
        ctx.lineTo(-8, -22);
        ctx.closePath();
        ctx.fill();

        // Carenado, tanque y colín (Rojo Racing Italika)
        ctx.fillStyle = '#e11d48';
        ctx.beginPath();
        ctx.moveTo(-26, -27); // Punta del colín
        ctx.lineTo(-9, -24);  // Asiento
        ctx.lineTo(4, -31);   // Tanque superior
        ctx.lineTo(18, -27);  // Carenado frontal
        ctx.lineTo(27, -21);  // Faro
        ctx.lineTo(15, -16);  // Quilla frontal
        ctx.lineTo(-4, -19);
        ctx.closePath();
        ctx.fill();

        // Franja blanca/azul deportiva en tanque
        ctx.strokeStyle = '#f8fafc';
        ctx.lineWidth = 2;
        ctx.beginPath();
        ctx.moveTo(-4, -26);
        ctx.lineTo(14, -24);
        ctx.stroke();

        // Luz trasera LED
        ctx.fillStyle = '#ff2a55';
        ctx.fillRect(-28, -27, 3, 3);

        // Piloto estilizado (postura deportiva)
        // Torso
        ctx.strokeStyle = '#0f172a';
        ctx.lineWidth = 5.5;
        ctx.lineCap = 'round';
        ctx.beginPath();
        ctx.moveTo(-8, -26);
        ctx.lineTo(2, -39);
        ctx.stroke();

        // Brazo hacia el manillar
        ctx.strokeStyle = '#334155';
        ctx.lineWidth = 3.5;
        ctx.beginPath();
        ctx.moveTo(1, -37);
        ctx.lineTo(13, -29);
        ctx.stroke();

        // Casco integral
        ctx.fillStyle = '#f8fafc';
        ctx.beginPath();
        ctx.arc(5, -44, 6.2, 0, Math.PI * 2);
        ctx.fill();

        // Visor oscuro del casco
        ctx.fillStyle = '#0284c7';
        ctx.beginPath();
        ctx.arc(7.5, -44, 3.8, -0.5, 0.8);
        ctx.fill();

        ctx.restore();
    }

    drawHud() {
        const ctx = this.ctx;
        const isTurbo = this.turboTimer > 0;
        const speedKmh = this.roadProgress < 1
            ? 0
            : Math.round((isTurbo ? 148 : 86) + Math.sin(this.time * 5) * 4);

        ctx.save();
        // Etiqueta superior izquierda
        ctx.fillStyle = 'rgba(15, 23, 42, 0.78)';
        ctx.strokeStyle = 'rgba(56, 189, 248, 0.35)';
        ctx.lineWidth = 1;
        ctx.beginPath();
        ctx.roundRect(12, 12, 185, 44, 8);
        ctx.fill();
        ctx.stroke();

        ctx.fillStyle = '#38bdf8';
        ctx.font = 'bold 10px monospace';
        ctx.fillText(this.roadProgress < 1 ? 'TRAZANDO RUTA DE PRUEBA...' : 'TELEMETRÍA DE PISTA ACTIVA', 22, 28);

        ctx.fillStyle = '#f8fafc';
        ctx.font = 'bold 13px monospace';
        ctx.fillText(`${speedKmh} KM/H  |  ${isTurbo ? 'MODO SPORT' : 'CRUCERO'}`, 22, 46);

        // Indicación inferior derecha
        ctx.fillStyle = 'rgba(203, 213, 225, 0.75)';
        ctx.font = '11px sans-serif';
        ctx.textAlign = 'right';
        ctx.fillText('Clic en pista para impulso Sport', this.width - 14, this.height - 12);
        ctx.restore();
    }

    loop(timestamp) {
        if (!this.lastTimestamp) this.lastTimestamp = timestamp;
        const dt = Math.min((timestamp - this.lastTimestamp) / 1000, 0.05);
        this.lastTimestamp = timestamp;
        this.time += dt;

        if (this.turboTimer > 0) {
            this.turboTimer = Math.max(0, this.turboTimer - dt);
        }

        // 1. Progreso del dibujo de carretera
        if (this.roadProgress < 1) {
            this.roadProgress = Math.min(1, this.roadProgress + dt * 0.65);
        } else {
            // 2. Avance de la motocicleta una vez trazada la carretera
            const velocity = this.turboTimer > 0 ? 0.56 : 0.30;
            this.motoProgress += dt * velocity;
            this.wheelAngle += dt * (this.turboTimer > 0 ? 28 : 15);

            if (this.motoProgress > 1.14) {
                this.motoProgress = -0.12;
            }
        }

        // Renderizado de escena
        this.drawBackgroundGrid();
        this.drawRoad();
        this.updateAndDrawParticles(dt);

        if (this.roadProgress >= 0.92 && this.motoProgress >= -0.10 && this.motoProgress <= 1.12) {
            const clampedT = Math.max(0, Math.min(1, this.motoProgress));
            const pt = this.getPointAt(clampedT);
            const ang = this.getAngleAt(clampedT);
            this.drawMotorcycle(pt.x, pt.y, ang);
        }

        this.drawHud();
        requestAnimationFrame((ts) => this.loop(ts));
    }
}

document.addEventListener('DOMContentLoaded', () => {
    const animacion = new CesitMotoCanvas('cesitMotoCanvas');
    const btnReplay = document.getElementById('btnReplayRuta');
    if (btnReplay && animacion) {
        btnReplay.addEventListener('click', () => animacion.resetAnimation());
    }
});