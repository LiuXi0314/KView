import Foundation

/// Comprehensive 100% offline SVG diagram rendering engine for all Mermaid and PlantUML diagram types.
/// Injected into MarkdownPreviewView's WKWebView HTML template.
enum DiagramRenderers {
    static let script: String = #"""
      // =========================================================================
      // KView Comprehensive Offline Diagram Engine (Mermaid + PlantUML)
      // =========================================================================

      const DIAG_PALETTE = [
        "#6FA6FF", "#98C379", "#E5C07B", "#C678DD",
        "#56B6C2", "#E06C75", "#D19A66", "#7DCFFF"
      ];

      function normalizeDiagramColor(raw) {
        if (!raw) return "";
        let c = String(raw).trim().replace(/;+$/, "").trim();
        if (!c || /^transparent$/i.test(c) || /^none$/i.test(c)) return c.toLowerCase();
        if (/^(?:rgb|rgba|hsl|hsla)\(/i.test(c)) return c;
        if (/^#?(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(c)) {
          return c.startsWith("#") ? c : ("#" + c);
        }
        const stripped = c.startsWith("#") ? c.slice(1) : c;
        if (/^[a-zA-Z]+$/.test(stripped)) return stripped.toLowerCase();
        return "";
      }

      function pickContrastTextColor(fillColor) {
        if (!fillColor) return "var(--heading)";
        const c = fillColor.trim().toLowerCase();
        let r = null, g = null, b = null;
        if (c.startsWith("#")) {
          const h = c.slice(1);
          if (h.length === 3 || h.length === 4) {
            r = parseInt(h[0] + h[0], 16);
            g = parseInt(h[1] + h[1], 16);
            b = parseInt(h[2] + h[2], 16);
          } else if (h.length === 6 || h.length === 8) {
            r = parseInt(h.slice(0, 2), 16);
            g = parseInt(h.slice(2, 4), 16);
            b = parseInt(h.slice(4, 6), 16);
          }
        } else {
          const rgbM = c.match(/^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)/);
          if (rgbM) { r = Number(rgbM[1]); g = Number(rgbM[2]); b = Number(rgbM[3]); }
        }
        if (r !== null && g !== null && b !== null) {
          const lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
          return lum > 0.58 ? "#1A202C" : "#F4F6FB";
        }
        const darkNames = new Set([
          "black","navy","darkblue","mediumblue","blue","darkgreen","green","teal","darkcyan",
          "midnightblue","indigo","purple","darkmagenta","darkred","maroon","brown","firebrick",
          "crimson","darkslategray","darkslategrey","dimgray","dimgrey","slateblue","darkslateblue",
          "darkolivegreen","forestgreen","seagreen","saddlebrown","sienna","rebeccapurple","blueviolet"
        ]);
        if (darkNames.has(c)) return "#F4F6FB";
        return "#1A202C";
      }

      function parseMermaidStyleProps(propStr) {
        const out = {};
        if (!propStr) return out;
        for (const part of propStr.split(",")) {
          const colon = part.indexOf(":");
          if (colon === -1) continue;
          const k = part.slice(0, colon).trim().toLowerCase();
          const v = part.slice(colon + 1).trim();
          if (!v) continue;
          if (k === "fill" || k === "background" || k === "background-color") out.fill = normalizeDiagramColor(v);
          else if (k === "stroke") out.stroke = normalizeDiagramColor(v);
          else if (k === "color") out.color = normalizeDiagramColor(v);
          else if (k === "stroke-width") out.strokeWidth = v.replace(/px$/i, "").trim();
          else if (k === "stroke-dasharray") out.dasharray = v;
        }
        return out;
      }

      function wrapDiagramBox(badgeLabel, svgHtml) {
        return `<div class="uml-box" data-zoom="1" data-badge="${escapeHtml(badgeLabel || "diagram")}">
          <div class="uml-box-header">
            <span class="uml-badge">${escapeHtml(badgeLabel || "DIAGRAM")}</span>
            <span class="uml-zoom-bar">
              <button class="uml-zbtn" title="缩小图表" onclick="window.zoomDiagram(this, -0.2)">−</button>
              <span class="uml-zval" title="重置为 100%" onclick="window.zoomDiagram(this, 0)">100%</span>
              <button class="uml-zbtn" title="放大图表" onclick="window.zoomDiagram(this, 0.2)">+</button>
              <button class="uml-zbtn" title="适应容器宽度" onclick="window.zoomDiagram(this, 'fit')">适配</button>
              <button class="uml-zbtn" title="复制高清 PNG 到剪贴板" onclick="window.copyDiagramPNG(this)">复制图</button>
              <button class="uml-zbtn" title="导出为独立 SVG 文件" onclick="window.exportDiagramSVG(this)">导出SVG</button>
            </span>
          </div>
          <div class="uml-svg-stage">${svgHtml}</div>
        </div>`;
      }

      function buildStandaloneSVG(svgEl) {
        const cs = getComputedStyle(document.documentElement);
        const resolveVar = (name, fallback) => (cs.getPropertyValue(name) || "").trim() || fallback;
        const bgColor = resolveVar("--uml-bg", "#1F232B");
        const w = parseFloat(svgEl.getAttribute("width")) || svgEl.viewBox.baseVal.width || svgEl.getBoundingClientRect().width || 640;
        const h = parseFloat(svgEl.getAttribute("height")) || svgEl.viewBox.baseVal.height || svgEl.getBoundingClientRect().height || 360;
        const clone = svgEl.cloneNode(true);
        clone.setAttribute("xmlns", "http://www.w3.org/2000/svg");
        clone.setAttribute("width", String(Math.ceil(w)));
        clone.setAttribute("height", String(Math.ceil(h)));
        clone.removeAttribute("style");

        const bgRect = document.createElementNS("http://www.w3.org/2000/svg", "rect");
        bgRect.setAttribute("x", "0");
        bgRect.setAttribute("y", "0");
        bgRect.setAttribute("width", "100%");
        bgRect.setAttribute("height", "100%");
        bgRect.setAttribute("rx", "10");
        bgRect.setAttribute("fill", bgColor);
        clone.insertBefore(bgRect, clone.firstChild);

        let xml = new XMLSerializer().serializeToString(clone);
        xml = xml.replace(/var\((--[a-zA-Z0-9_-]+)\)/g, (_, vName) => resolveVar(vName, "#888888"));
        if (document.documentElement.getAttribute("data-scheme") === "light") {
          const nodeBg = resolveVar("--svg-node-bg", "#FFFFFF");
          const laneBg = resolveVar("--svg-lane-bg", "#EEF2F8");
          const titleTxt = resolveVar("--svg-title-text", "#1E293B");
          const subTxt = resolveVar("--svg-sub-text", "#475569");
          xml = xml
            .replace(/fill="#(?:1C1F2B|1B1D26|1E212E|1B1D27|1C1E28)"/gi, `fill="${nodeBg}"`)
            .replace(/fill="#232736"/gi, `fill="${laneBg}"`)
            .replace(/fill="#13141A"/gi, `fill="${bgColor}"`)
            .replace(/fill="#(?:E6E9F4|EEF0F8)"/gi, `fill="${titleTxt}"`)
            .replace(/fill="#(?:C8CDD9|B7C5E8|A9B1D6|B6C2E8|8B96B8|9AA2BC)"/gi, `fill="${subTxt}"`);
        }
        return { xml, width: Math.ceil(w), height: Math.ceil(h) };
      }

      window.copyDiagramPNG = function(btn) {
        const box = btn.closest(".uml-box");
        const svg = box && box.querySelector(".uml-svg-stage svg");
        if (!svg) return;
        const { xml, width, height } = buildStandaloneSVG(svg);
        const scale = 2;
        const canvas = document.createElement("canvas");
        canvas.width = width * scale;
        canvas.height = height * scale;
        const ctx = canvas.getContext("2d");
        const img = new Image();
        const dataUrl = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(xml);
        img.onload = function() {
          ctx.scale(scale, scale);
          ctx.drawImage(img, 0, 0, width, height);
          const pngBase64 = canvas.toDataURL("image/png").replace(/^data:image\/png;base64,/, "");
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.copyImage) {
            window.webkit.messageHandlers.copyImage.postMessage(pngBase64);
          }
          const old = btn.textContent;
          btn.textContent = "已复制";
          setTimeout(() => { btn.textContent = old; }, 1200);
        };
        img.src = dataUrl;
      };

      window.exportDiagramSVG = function(btn) {
        const box = btn.closest(".uml-box");
        const svg = box && box.querySelector(".uml-svg-stage svg");
        if (!svg) return;
        const { xml } = buildStandaloneSVG(svg);
        const badge = (box.getAttribute("data-badge") || "diagram")
          .toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "") || "diagram";
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.saveSVG) {
          window.webkit.messageHandlers.saveSVG.postMessage({ svg: xml, name: badge + ".svg" });
        }
      };

      window.zoomDiagram = function(btn, delta) {
        const box = btn.closest(".uml-box");
        if (!box) return;
        const svg = box.querySelector(".uml-svg-stage svg");
        const valEl = box.querySelector(".uml-zval");
        if (!svg) return;
        if (!svg.dataset.natW) {
          const w = parseFloat(svg.getAttribute("width")) || svg.getBoundingClientRect().width || 600;
          const h = parseFloat(svg.getAttribute("height")) || svg.getBoundingClientRect().height || 300;
          svg.dataset.natW = String(w);
          svg.dataset.natH = String(h);
        }
        const natW = parseFloat(svg.dataset.natW);
        const natH = parseFloat(svg.dataset.natH);
        let cur = parseFloat(box.dataset.zoom || "1");
        if (delta === "fit") {
          svg.style.width = "";
          svg.style.height = "";
          svg.style.maxWidth = "100%";
          box.dataset.zoom = "1";
          if (valEl) valEl.textContent = "适配";
          return;
        }
        cur = delta === 0 ? 1 : Math.min(3.0, Math.max(0.4, Math.round((cur + delta) * 10) / 10));
        box.dataset.zoom = String(cur);
        svg.style.maxWidth = "none";
        svg.style.width = Math.round(natW * cur) + "px";
        svg.style.height = Math.round(natH * cur) + "px";
        if (valEl) valEl.textContent = Math.round(cur * 100) + "%";
      };

      // ===== Unified Diagram Kind Detector =====
      function isPlantUMLActivity(rawCode) {
        if (/^\s*(?:class|interface|abstract|enum|struct|component|usecase|node|cloud|database|state|entity|object|robust|concise)\s+[A-Za-z0-9_"\u4e00-\u9fff]/m.test(rawCode)) return false;
        return /^\s*(?:start|stop|repeat|fork|partition\s+|if\s*[\(（].+[\)）]\s*then\b|\|[^|\n]+\||:[^:\n]+|\(\*\))/m.test(rawCode);
      }

      function isPlantUMLC4(rawCode) {
        return /\b(?:Person|Person_Ext|System|System_Ext|SystemDb|SystemQueue|Container|Container_Ext|ContainerDb|ContainerQueue|Component|Component_Ext|ComponentDb|System_Boundary|Container_Boundary|Enterprise_Boundary|Boundary|Rel|Rel_D|Rel_U|Rel_L|Rel_R|Rel_Back|BiRel)\s*\(/m.test(rawCode);
      }

      function isPlantUMLState(rawCode) {
        if (/^\s*state\s+/m.test(rawCode)) return true;
        if (/\[\*\]\s*-+>|-+>\s*\[\*\]/m.test(rawCode)) return true;
        return false;
      }

      function isPlantUMLUseCase(rawCode) {
        if (/^\s*usecase\b/im.test(rawCode)) return true;
        if (/^\s*actor\b/im.test(rawCode) && /\([^)\n]+\)/.test(rawCode)) return true;
        if (/^\s*:[^:\n]+:\s*-+>\s*\([^)\n]+\)/m.test(rawCode)) return true;
        return false;
      }

      function isPlantUMLComponent(rawCode) {
        if (/^\s*(?:component|node|cloud|artifact|frame|folder|storage|queue|stack|card|file|agent|hexagon|rectangle|object)\s+/im.test(rawCode)) return true;
        if (/^\s*\[[^\]\n]+\]\s*(?:-+|\.\.+|==+)>?/m.test(rawCode)) return true;
        if (/^\s*package\s+.+\{/im.test(rawCode) && !/^\s*(?:class|interface|abstract|enum|struct)\s+/im.test(rawCode)) return true;
        return false;
      }

      function isPlantUMLER(rawCode) {
        return /^\s*entity\s+/im.test(rawCode) && /(?:\|\||\}o|\|\{|o\{|\}l|\|o)--(?:\|\||o\{|\|\{|\}o|o\||\{)/m.test(rawCode);
      }

      function isPlantUMLTiming(rawCode) {
        return /^\s*(?:robust|concise|clock|binary)\s+/im.test(rawCode);
      }

      function isSequenceDiagram(lang, rawCode) {
        const l = (lang || "").toLowerCase().trim();
        if (/^\s*sequenceDiagram\b/m.test(rawCode)) return true;
        if (["plantuml", "puml", "uml"].includes(l) || /^\s*@startuml\b/m.test(rawCode)) {
          if (/^\s*(?:class|interface|abstract|enum|struct|component|usecase|node|cloud|state|entity|object|robust|concise)\s+/im.test(rawCode)) return false;
          if (isPlantUMLC4(rawCode) || isPlantUMLActivity(rawCode) || isPlantUMLComponent(rawCode) || isPlantUMLUseCase(rawCode)) return false;
          if (/^\s*(?:participant|actor|boundary|control|entity|database|collections)\s+/im.test(rawCode)) return true;
          if (/^\s*["A-Za-z0-9_.\u4e00-\u9fff\s]+?\s*(?:-->>|->>|-->|->|<-|<--)\s*["A-Za-z0-9_.\u4e00-\u9fff\s]+?\s*:\s*.+$/m.test(rawCode)) return true;
        }
        return false;
      }

      function detectDiagramKind(lang, rawCode) {
        const l = (lang || "").toLowerCase().trim();
        const code = rawCode || "";

        // Explicit PlantUML @start* directives
        if (/^\s*@startmindmap\b/im.test(code)) return { type: "puml_mindmap", badge: "PLANTUML MINDMAP" };
        if (/^\s*@startwbs\b/im.test(code)) return { type: "puml_wbs", badge: "PLANTUML WBS" };
        if (/^\s*@startgantt\b/im.test(code)) return { type: "puml_gantt", badge: "PLANTUML GANTT" };
        if (/^\s*@startjson\b/im.test(code)) return { type: "puml_json", badge: "PLANTUML JSON" };
        if (/^\s*@startyaml\b/im.test(code)) return { type: "puml_yaml", badge: "PLANTUML YAML" };
        if (/^\s*@startnwdiag\b/im.test(code)) return { type: "puml_nwdiag", badge: "PLANTUML NWDIAG" };
        if (/^\s*@startsalt\b/im.test(code)) return { type: "puml_salt", badge: "PLANTUML SALT" };

        // Mermaid explicit headers
        if (/^\s*(?:graph|flowchart)\b/m.test(code)) return { type: "flowchart", badge: "MERMAID FLOWCHART" };
        if (/^\s*sequenceDiagram\b/m.test(code)) return { type: "sequence", badge: "MERMAID SEQUENCE" };
        if (/^\s*classDiagram\b/m.test(code)) return { type: "uml", badge: "MERMAID CLASS" };
        if (/^\s*stateDiagram(?:-v2)?\b/m.test(code)) return { type: "state", badge: "MERMAID STATE" };
        if (/^\s*erDiagram\b/m.test(code)) return { type: "er", badge: "MERMAID ER" };
        if (/^\s*mindmap\b/m.test(code)) return { type: "mindmap", badge: "MERMAID MINDMAP" };
        if (/^\s*gantt\b/m.test(code)) return { type: "gantt", badge: "MERMAID GANTT" };
        if (/^\s*timeline\b/m.test(code)) return { type: "timeline", badge: "MERMAID TIMELINE" };
        if (/^\s*pie\b/m.test(code)) return { type: "pie", badge: "MERMAID PIE" };
        if (/^\s*gitGraph\b/m.test(code)) return { type: "gitgraph", badge: "MERMAID GITGRAPH" };
        if (/^\s*quadrantChart\b/m.test(code)) return { type: "quadrant", badge: "MERMAID QUADRANT" };
        if (/^\s*xychart(?:-beta)?\b/m.test(code)) return { type: "xychart", badge: "MERMAID XYCHART" };
        if (/^\s*journey\b/m.test(code)) return { type: "journey", badge: "MERMAID JOURNEY" };
        if (/^\s*sankey(?:-beta)?\b/m.test(code)) return { type: "sankey", badge: "MERMAID SANKEY" };
        if (/^\s*kanban\b/m.test(code)) return { type: "kanban", badge: "MERMAID KANBAN" };
        if (/^\s*(?:C4Context|C4Container|C4Component|C4Dynamic|C4Deployment)\b/m.test(code)) return { type: "c4", badge: "MERMAID C4" };
        if (/^\s*(?:architecture-beta|block-beta)\b/m.test(code)) return { type: "block", badge: "MERMAID ARCHITECTURE" };
        if (/^\s*requirementDiagram\b/m.test(code)) return { type: "requirement", badge: "MERMAID REQUIREMENT" };
        if (/^\s*packet(?:-beta)?\b/m.test(code)) return { type: "packet", badge: "MERMAID PACKET" };
        if (/^\s*radar(?:-beta)?\b/m.test(code)) return { type: "radar", badge: "MERMAID RADAR" };
        if (/^\s*treemap(?:-beta)?\b/m.test(code)) return { type: "treemap", badge: "MERMAID TREEMAP" };
        if (/^\s*zenuml\b/m.test(code)) return { type: "sequence", badge: "MERMAID ZENUML" };

        // PlantUML detection
        const isPumlTag = ["plantuml", "puml", "uml", "classdiagram", "class-diagram"].includes(l) || /^\s*@startuml\b/im.test(code);
        if (isPumlTag) {
          if (isPlantUMLC4(code)) return { type: "c4", badge: "PLANTUML C4" };
          if (isPlantUMLTiming(code)) return { type: "timing", badge: "PLANTUML TIMING" };
          if (isPlantUMLER(code)) return { type: "er", badge: "PLANTUML ER" };
          if (isPlantUMLState(code)) return { type: "state", badge: "PLANTUML STATE" };
          if (isPlantUMLUseCase(code)) return { type: "usecase", badge: "PLANTUML USECASE" };
          if (isPlantUMLActivity(code)) return { type: "activity", badge: "PLANTUML ACTIVITY" };
          if (isSequenceDiagram(l, code)) return { type: "sequence", badge: "PLANTUML SEQUENCE" };
          if (isPlantUMLComponent(code)) return { type: "component", badge: "PLANTUML COMPONENT" };
          return { type: "uml", badge: "PLANTUML CLASS" };
        }

        if (["mermaid", "mermaiduml", "mermaid-uml"].includes(l)) {
          return { type: "flowchart", badge: "MERMAID" };
        }
        return null;
      }

      // ===== Helper: Strip @start* / @end* =====
      function stripPumlEnvelope(rawCode) {
        return rawCode.replace(/\r\n/g, "\n").split("\n")
          .filter(l => !/^\s*@(?:start|end)\w+\b/i.test(l))
          .join("\n").trim();
      }

      // ===== 1. Enhanced Sequence Diagram (Mermaid + PlantUML + alt/opt/loop/par/note/divider) =====
      function renderEnhancedSequenceDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const actors = [];
        const actorMap = new Map();
        const aliasMap = new Map();
        const events = [];
        const frameStack = [];
        const frames = [];
        let autonumber = false;
        let msgCounter = 0;

        function ensureActor(rawId, label, kind, color) {
          const clean = rawId.trim().replace(/^["']|["']$/g, "");
          const key = aliasMap.get(clean) || clean;
          if (!key) return null;
          if (!actorMap.has(key)) {
            const obj = { id: key, label: label || key, kind: kind || "participant", color: normalizeDiagramColor(color) };
            actorMap.set(key, obj);
            actors.push(obj);
          } else {
            const existing = actorMap.get(key);
            if (label && existing.label === key) existing.label = label;
            if (kind && existing.kind === "participant") existing.kind = kind;
            if (color) existing.color = normalizeDiagramColor(color);
          }
          return actorMap.get(key);
        }

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || line === "sequenceDiagram" || line === "zenuml" || /^@(start|end)uml\b/i.test(line)
              || line.startsWith("'") || line.startsWith("%%")
              || /^(?:skinparam|title|hide|show|box\b|end\s+box|activate|deactivate|destroy|create)\b/i.test(line)) {
            continue;
          }
          if (/^autonumber\b/i.test(line)) { autonumber = true; continue; }

          const declAlias = line.match(/^(participant|actor|boundary|control|entity|database|collections)\s+"([^"]+)"\s+as\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)(?:\s+(#[A-Za-z0-9]+))?$/i);
          if (declAlias) { aliasMap.set(declAlias[3], declAlias[3]); ensureActor(declAlias[3], declAlias[2], declAlias[1].toLowerCase(), declAlias[4]); continue; }

          const declSimple = line.match(/^(participant|actor|boundary|control|entity|database|collections)\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)(?:\s+as\s+([^#]+?))?(?:\s+(#[A-Za-z0-9]+))?$/i);
          if (declSimple) { ensureActor(declSimple[2], (declSimple[3] || declSimple[2]).trim().replace(/^["']|["']$/g, ""), declSimple[1].toLowerCase(), declSimple[4]); continue; }

          const divMatch = line.match(/^==\s*(.+?)\s*==$/);
          if (divMatch) { events.push({ kind: "divider", text: divMatch[1] }); continue; }

          const delayMatch = line.match(/^\.\.\.(?:\s*(.+?)\s*\.\.\.)?$/);
          if (delayMatch) { events.push({ kind: "divider", text: delayMatch[1] || "..." }); continue; }

          const noteMatch = line.match(/^note\s+(left|right|over)\s+(?:of\s+)?([^:]+?)\s*:\s*(.+)$/i);
          if (noteMatch) {
            const pos = noteMatch[1].toLowerCase();
            const targets = noteMatch[2].split(",").map(s => ensureActor(s)).filter(Boolean).map(a => a.id);
            if (targets.length > 0) events.push({ kind: "note", pos, targets, text: noteMatch[3].trim() });
            continue;
          }

          const frameStart = line.match(/^(alt|opt|loop|par|group|critical|break|rect)\b(.*)$/i);
          if (frameStart) {
            const fKind = frameStart[1].toUpperCase();
            const rawArg = frameStart[2].trim();
            const rectCol = fKind === "RECT" ? normalizeDiagramColor(rawArg) : "";
            const f = { kind: fKind, label: rectCol ? "" : rawArg, bgColor: rectCol, startIdx: events.length, branches: [], endIdx: events.length };
            frameStack.push(f);
            frames.push(f);
            continue;
          }
          const frameElse = line.match(/^(else|and|option)\b(.*)$/i);
          if (frameElse && frameStack.length > 0) {
            frameStack[frameStack.length - 1].branches.push({ idx: events.length, label: frameElse[2].trim() || frameElse[1] });
            continue;
          }
          if (/^end$/i.test(line)) {
            if (frameStack.length > 0) {
              const f = frameStack.pop();
              f.endIdx = Math.max(f.startIdx, events.length - 1);
            }
            continue;
          }

          const msgMatch = line.match(/^("?[^"\-<>:]+"?)\s*(-->>|->>|-->|->|<--|<-|--x|-x|--\)|-\))\s*[+-]?\s*("?[^"\-<>:]+"?)\s*:\s*(.*)$/);
          if (msgMatch) {
            const op = msgMatch[2];
            const left = ensureActor(msgMatch[1]);
            const right = ensureActor(msgMatch[3]);
            if (left && right) {
              const rev = op.startsWith("<");
              msgCounter++;
              const prefix = autonumber ? `${msgCounter}. ` : "";
              events.push({
                kind: "msg",
                from: rev ? right.id : left.id,
                to: rev ? left.id : right.id,
                dashed: op.startsWith("--") || op.includes("--"),
                text: prefix + msgMatch[4].trim()
              });
            }
          }
        }

        for (const f of frameStack) f.endIdx = Math.max(f.startIdx, events.length - 1);
        if (actors.length === 0 || events.length === 0) {
          return `<pre><span class="lang-badge">${escapeHtml(badgeLabel || "sequence")}</span><code>${escapeHtml(rawCode)}</code></pre>`;
        }

        const colW = Math.max(138, ...actors.map(a => Math.ceil(measureTextUnits(a.label) * 7.8) + 40));
        const gap = 36;
        const padX = 36;
        const headY = 20;
        const headH = 38;
        const rowH = 44;
        const totalW = padX * 2 + actors.length * colW + Math.max(0, actors.length - 1) * gap;
        const firstRowY = headY + headH + 34;
        const footY = firstRowY + events.length * rowH + 20;
        const totalH = footY + headH + 20;
        const posX = new Map();
        actors.forEach((a, i) => posX.set(a.id, padX + i * (colW + gap) + colW / 2));

        const uid = "s" + Math.random().toString(36).slice(2, 7);
        const svg = [];
        svg.push(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`);
        svg.push(`<defs><marker id="${uid}-arr" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="8.5" markerHeight="8.5" orient="auto"><path d="M 1.5 1.5 L 8.5 5 L 1.5 8.5" fill="none" stroke="var(--accent)" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></marker></defs>`);

        // Render alt/loop/opt/rect frames behind lifelines
        frames.forEach((f, fi) => {
          const y1 = firstRowY + f.startIdx * rowH - 24;
          const y2 = firstRowY + (f.endIdx + 1) * rowH - 12;
          const fx = padX - 14 + (fi % 3) * 6;
          const fw = totalW - fx * 2;
          if (y2 > y1) {
            const fCol = f.bgColor || DIAG_PALETTE[fi % DIAG_PALETTE.length];
            const fOp = f.bgColor ? "0.22" : "0.055";
            svg.push(`<rect x="${fx}" y="${y1}" width="${fw}" height="${y2 - y1}" rx="8" fill="${fCol}" fill-opacity="${fOp}" stroke="${fCol}" stroke-opacity="0.55" stroke-width="1.15"/>`);
            if (!f.bgColor || f.label) {
              const tagText = f.label ? `${f.kind} [${f.label}]` : f.kind;
              const tw = Math.max(54, Math.ceil(measureTextUnits(tagText) * 6.8) + 18);
              svg.push(`<rect x="${fx}" y="${y1}" width="${tw}" height="19" rx="4" fill="var(--surface)" stroke="${fCol}" stroke-opacity="0.6" stroke-width="1"/>`);
              svg.push(`<text x="${fx + 9}" y="${y1 + 13}" fill="${fCol}" font-family="SF Mono, Menlo, monospace" font-size="10.5" font-weight="600">${escapeHtml(tagText)}</text>`);
            }
            for (const b of f.branches) {
              const by = firstRowY + b.idx * rowH - 18;
              svg.push(`<line x1="${fx}" y1="${by}" x2="${fx + fw}" y2="${by}" stroke="${fCol}" stroke-opacity="0.5" stroke-width="1" stroke-dasharray="4 3"/>`);
              if (b.label) {
                svg.push(`<text x="${fx + 10}" y="${by + 13}" fill="var(--muted)" font-family="SF Mono, Menlo, monospace" font-size="10.5">[${escapeHtml(b.label)}]</text>`);
              }
            }
          }
        });

        const actorKindCol = { actor: "#6FA6FF", database: "#56B6C2", control: "#C678DD", boundary: "#E5C07B", entity: "#98C379", collections: "#D19A66" };
        // Lifelines & headers/footers
        actors.forEach((a, ai) => {
          const cx = posX.get(a.id);
          const accent = actorKindCol[a.kind] || DIAG_PALETTE[ai % DIAG_PALETTE.length];
          const fill = a.color || accent;
          const fillOp = a.color ? "1" : "0.14";
          const stroke = a.color ? a.color : accent;
          const textFill = a.color ? pickContrastTextColor(a.color) : "var(--heading)";
          svg.push(`<line x1="${cx}" y1="${headY + headH}" x2="${cx}" y2="${footY}" stroke="var(--border)" stroke-width="1.2" stroke-dasharray="5 4"/>`);
          svg.push(`<rect x="${cx - colW / 2}" y="${headY}" width="${colW}" height="${headH}" rx="8" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="0.75" stroke-width="1.2"/>`);
          svg.push(`<text x="${cx}" y="${headY + 23}" text-anchor="middle" fill="${textFill}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5" font-weight="600">${escapeHtml(a.label)}</text>`);
          svg.push(`<rect x="${cx - colW / 2}" y="${footY}" width="${colW}" height="${headH}" rx="8" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="0.75" stroke-width="1.2"/>`);
          svg.push(`<text x="${cx}" y="${footY + 23}" text-anchor="middle" fill="${textFill}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5" font-weight="600">${escapeHtml(a.label)}</text>`);
        });

        // Events
        events.forEach((ev, idx) => {
          const y = firstRowY + idx * rowH;
          if (ev.kind === "divider") {
            svg.push(`<line x1="${padX}" y1="${y}" x2="${totalW - padX}" y2="${y}" stroke="var(--border)" stroke-width="1.2" stroke-dasharray="3 3"/>`);
            const pw = Math.max(54, Math.ceil(measureTextUnits(ev.text) * 7.2) + 22);
            svg.push(`<rect x="${totalW / 2 - pw / 2}" y="${y - 10}" width="${pw}" height="20" rx="10" fill="var(--surface)" stroke="var(--border)" stroke-width="1"/>`);
            svg.push(`<text x="${totalW / 2}" y="${y + 4}" text-anchor="middle" fill="var(--muted)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11" font-weight="600">${escapeHtml(ev.text)}</text>`);
          } else if (ev.kind === "note") {
            const xs = ev.targets.map(t => posX.get(t)).filter(v => v != null);
            const nw = Math.max(96, Math.ceil(measureTextUnits(ev.text) * 7.2) + 20);
            let nx = (xs[0] + xs[xs.length - 1]) / 2 - nw / 2;
            if (ev.pos === "left") nx = xs[0] - nw - 12;
            else if (ev.pos === "right") nx = xs[0] + 12;
            nx = Math.max(12, Math.min(totalW - nw - 12, nx));
            svg.push(`<rect x="${nx}" y="${y - 12}" width="${nw}" height="24" rx="5" fill="var(--quote-bg)" stroke="var(--accent)" stroke-opacity="0.5" stroke-width="1"/>`);
            svg.push(`<text x="${nx + nw / 2}" y="${y + 4}" text-anchor="middle" fill="var(--text)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11.5">${escapeHtml(ev.text)}</text>`);
          } else if (ev.kind === "msg") {
            const x1 = posX.get(ev.from), x2 = posX.get(ev.to);
            const dash = ev.dashed ? ` stroke-dasharray="5 4"` : "";
            if (x1 === x2) {
              svg.push(`<path d="M ${x1} ${y - 8} H ${x1 + 38} V ${y + 12} H ${x1}" fill="none" stroke="var(--accent)" stroke-width="1.4"${dash} marker-end="url(#${uid}-arr)"/>`);
              svg.push(`<text x="${x1 + 44}" y="${y + 5}" fill="var(--text)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12">${escapeHtml(ev.text)}</text>`);
            } else {
              svg.push(`<line x1="${x1}" y1="${y}" x2="${x2}" y2="${y}" stroke="var(--accent)" stroke-width="1.4"${dash} marker-end="url(#${uid}-arr)"/>`);
              svg.push(`<text x="${(x1 + x2) / 2}" y="${y - 7}" text-anchor="middle" fill="var(--text)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12">${escapeHtml(ev.text)}</text>`);
            }
          }
        });

        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "SEQUENCE DIAGRAM", svg.join(""));
      }

      // ===== 2. State Diagram (Mermaid stateDiagram / stateDiagram-v2 & PlantUML State) =====
      function renderStateDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const states = new Map();
        const edges = [];
        const groups = [];
        const groupStack = [];
        const classDefs = new Map();
        const nodeStyles = new Map();
        let startCount = 0, endCount = 0;

        function ensureState(id, label, kind, color) {
          const clean = id.trim().replace(/^["']|["']$/g, "");
          if (!clean) return null;
          if (!states.has(clean)) {
            states.set(clean, {
              id: clean, label: label || clean, kind: kind || "state",
              color: normalizeDiagramColor(color),
              notes: [], group: groupStack.length > 0 ? groupStack[groupStack.length - 1] : null
            });
          } else {
            const st = states.get(clean);
            if (label && st.label === st.id) st.label = label;
            if (color) st.color = normalizeDiagramColor(color);
          }
          return states.get(clean);
        }

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || /^stateDiagram(?:-v2)?\b/i.test(line) || /^@(start|end)uml\b/i.test(line)
              || line.startsWith("%%") || line.startsWith("'") || /^(?:direction|skinparam|hide|title|note\b|end\s+note)/i.test(line)) continue;

          const cdM = line.match(/^classDef\s+([A-Za-z0-9_-]+)\s+(.+)$/i);
          if (cdM) { classDefs.set(cdM[1], parseMermaidStyleProps(cdM[2])); continue; }
          const stM = line.match(/^style\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)\s+(.+)$/i);
          if (stM) { nodeStyles.set(stM[1], Object.assign({}, nodeStyles.get(stM[1]) || {}, parseMermaidStyleProps(stM[2]))); continue; }
          const clM = line.match(/^class\s+([A-Za-z0-9_.,\s\u4e00-\u9fff-]+?)\s+([A-Za-z0-9_-]+)$/i);
          if (clM) {
            const props = classDefs.get(clM[2]);
            if (props) for (const id of clM[1].split(",")) { const k = id.trim(); if (k) nodeStyles.set(k, Object.assign({}, nodeStyles.get(k) || {}, props)); }
            continue;
          }

          const compMatch = line.match(/^state\s+(?:"([^"]+)"\s+as\s+)?([A-Za-z0-9_.\u4e00-\u9fff-]+)(?:\s+(#[A-Za-z0-9]+))?\s*\{\s*$/i);
          if (compMatch) {
            const g = { id: "g_" + groups.length, title: compMatch[1] || compMatch[2], color: normalizeDiagramColor(compMatch[3]) };
            groups.push(g);
            groupStack.push(g.id);
            continue;
          }
          if (line === "}") { if (groupStack.length > 0) groupStack.pop(); continue; }
          if (line === "--") continue;

          const aliasMatch = line.match(/^state\s+"([^"]+)"\s+as\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)(?:\s+(#[A-Za-z0-9]+))?$/i);
          if (aliasMatch) { ensureState(aliasMatch[2], aliasMatch[1], "state", aliasMatch[3]); continue; }

          const stateColOnly = line.match(/^state\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)\s+(#[A-Za-z0-9]+)$/i);
          if (stateColOnly) { ensureState(stateColOnly[1], stateColOnly[1], "state", stateColOnly[2]); continue; }

          const trMatch = line.match(/^(\[\*\]|[A-Za-z0-9_.\u4e00-\u9fff-]+)\s*-+>\s*(\[\*\]|[A-Za-z0-9_.\u4e00-\u9fff-]+)(?:\s*:\s*(.+))?$/);
          if (trMatch) {
            let fromId = trMatch[1], toId = trMatch[2];
            if (fromId === "[*]") { fromId = "__start_" + (startCount++); ensureState(fromId, "", "start"); }
            else ensureState(fromId);
            if (toId === "[*]") { toId = "__end_" + (endCount++); ensureState(toId, "", "end"); }
            else ensureState(toId);
            edges.push({ from: fromId, to: toId, label: (trMatch[3] || "").trim() });
            continue;
          }

          const descMatch = line.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s*:\s*(.+)$/);
          if (descMatch) {
            const st = ensureState(descMatch[1]);
            if (st) st.notes.push(descMatch[2].trim());
          }
        }

        const list = Array.from(states.values());
        if (list.length === 0) return `<pre><span class="lang-badge">state</span><code>${escapeHtml(rawCode)}</code></pre>`;

        for (const s of list) {
          if (s.kind === "start" || s.kind === "end") { s.w = 24; s.h = 24; }
          else {
            const maxU = Math.max(8, measureTextUnits(s.label), ...s.notes.map(measureTextUnits));
            s.w = Math.max(126, Math.ceil(maxU * 7.6) + 32);
            s.h = s.notes.length > 0 ? (34 + s.notes.length * 18 + 12) : 42;
          }
        }

        const rank = new Map(list.map(n => [n.id, 0]));
        for (let it = 0; it < list.length; it++) {
          for (const e of edges) {
            if (e.from === e.to) continue;
            const nr = (rank.get(e.from) || 0) + 1;
            if (nr > (rank.get(e.to) || 0) && nr < list.length) rank.set(e.to, nr);
          }
        }
        const layers = new Map();
        for (const n of list) {
          const r = rank.get(n.id) || 0;
          if (!layers.has(r)) layers.set(r, []);
          layers.get(r).push(n);
        }
        const keys = Array.from(layers.keys()).sort((a, b) => a - b);
        const hGap = 44, vGap = 58, padX = 40, padY = 36;
        const rowWs = keys.map(k => {
          const arr = layers.get(k);
          return arr.reduce((a, n) => a + n.w, 0) + Math.max(0, arr.length - 1) * hGap;
        });
        const totalW = Math.max(380, ...rowWs) + padX * 2;
        let curY = padY;
        for (let i = 0; i < keys.length; i++) {
          const arr = layers.get(keys[i]);
          let curX = (totalW - rowWs[i]) / 2;
          const rowH = Math.max(...arr.map(n => n.h));
          for (const n of arr) {
            n.x = curX;
            n.y = curY + (rowH - n.h) / 2;
            curX += n.w + hGap;
          }
          curY += rowH + vGap;
        }
        const totalH = Math.max(180, curY - vGap + padY);
        const uid = "st" + Math.random().toString(36).slice(2, 7);
        const svg = [];
        svg.push(`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`);
        svg.push(`<defs><marker id="${uid}-arr" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="8.5" markerHeight="8.5" orient="auto"><path d="M 1.5 1.5 L 8.5 5 L 1.5 8.5" fill="none" stroke="var(--accent)" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></marker></defs>`);

        groups.forEach((g, gi) => {
          const mem = list.filter(n => n.group === g.id);
          if (!mem.length) return;
          const gCol = g.color || DIAG_PALETTE[gi % DIAG_PALETTE.length];
          const x1 = Math.min(...mem.map(n => n.x)) - 16, y1 = Math.min(...mem.map(n => n.y)) - 30;
          const x2 = Math.max(...mem.map(n => n.x + n.w)) + 16, y2 = Math.max(...mem.map(n => n.y + n.h)) + 14;
          svg.push(`<rect x="${x1}" y="${y1}" width="${x2 - x1}" height="${y2 - y1}" rx="12" fill="${gCol}" fill-opacity="0.065" stroke="${gCol}" stroke-opacity="0.55" stroke-width="1.2" stroke-dasharray="5 4"/>`);
          svg.push(`<text x="${x1 + 12}" y="${y1 + 19}" fill="${gCol}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11.5" font-weight="600">${escapeHtml(g.title)}</text>`);
        });

        for (const e of edges) {
          const a = states.get(e.from), b = states.get(e.to);
          if (!a || !b) continue;
          const ax = a.x + a.w / 2, ay = a.y + a.h / 2, bx = b.x + b.w / 2, by = b.y + b.h / 2;
          let d, lx, ly;
          if (a === b) {
            const x1 = a.x + a.w, y1 = a.y + 10, y2 = a.y + a.h - 10;
            d = `M ${x1} ${y1} C ${x1 + 36} ${y1}, ${x1 + 36} ${y2}, ${x1} ${y2}`;
            lx = x1 + 38; ly = ay;
          } else if (Math.abs(ay - by) <= 22) {
            const x1 = ax < bx ? a.x + a.w : a.x, x2 = ax < bx ? b.x : b.x + b.w;
            d = `M ${x1} ${ay} L ${x2} ${by}`;
            lx = (x1 + x2) / 2; ly = ay - 12;
          } else {
            const y1 = ay < by ? a.y + a.h : a.y, y2 = ay < by ? b.y : b.y + b.h;
            const my = (y1 + y2) / 2;
            d = `M ${ax} ${y1} C ${ax} ${my}, ${bx} ${my}, ${bx} ${y2}`;
            lx = (ax + bx) / 2; ly = my;
          }
          svg.push(`<path d="${d}" fill="none" stroke="var(--accent)" stroke-opacity="0.85" stroke-width="1.4" marker-end="url(#${uid}-arr)"/>`);
          if (e.label) {
            const pw = Math.max(36, Math.ceil(measureTextUnits(e.label) * 7) + 14);
            svg.push(`<rect x="${lx - pw / 2}" y="${ly - 9}" width="${pw}" height="18" rx="9" fill="var(--code-bg)" stroke="var(--border)" stroke-width="1"/>`);
            svg.push(`<text x="${lx}" y="${ly + 3.5}" text-anchor="middle" fill="var(--text)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11">${escapeHtml(e.label)}</text>`);
          }
        }

        list.forEach((s, si) => {
          if (s.kind === "start") {
            svg.push(`<circle cx="${s.x + 12}" cy="${s.y + 12}" r="9" fill="#98C379"/>`);
          } else if (s.kind === "end") {
            svg.push(`<circle cx="${s.x + 12}" cy="${s.y + 12}" r="10" fill="none" stroke="#E06C75" stroke-width="1.8"/><circle cx="${s.x + 12}" cy="${s.y + 12}" r="5.5" fill="#E06C75"/>`);
          } else {
            const st = nodeStyles.get(s.id) || {};
            const customFill = st.fill || s.color;
            const defaultAccent = DIAG_PALETTE[si % DIAG_PALETTE.length];
            const fill = customFill || defaultAccent;
            const fillOp = customFill ? "1" : "0.12";
            const stroke = st.stroke || customFill || defaultAccent;
            const titleFill = st.color || (customFill ? pickContrastTextColor(customFill) : "var(--heading)");
            const noteFill = st.color || (customFill ? pickContrastTextColor(customFill) : "var(--muted)");
            svg.push(`<g transform="translate(${s.x}, ${s.y})">`);
            svg.push(`<rect x="0" y="0" width="${s.w}" height="${s.h}" rx="12" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="0.78" stroke-width="${st.strokeWidth || 1.25}"/>`);
            svg.push(`<text x="${s.w / 2}" y="${s.notes.length ? 22 : 25}" text-anchor="middle" fill="${titleFill}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="13" font-weight="600">${escapeHtml(s.label)}</text>`);
            if (s.notes.length) {
              svg.push(`<line x1="0" y1="30" x2="${s.w}" y2="30" stroke="${stroke}" stroke-opacity="0.35" stroke-width="1"/>`);
              s.notes.forEach((nt, ni) => {
                svg.push(`<text x="12" y="${46 + ni * 18}" fill="${noteFill}" font-family="SF Mono, Menlo, monospace" font-size="11.5">${escapeHtml(nt)}</text>`);
              });
            }
            svg.push(`</g>`);
          }
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "STATE DIAGRAM", svg.join(""));
      }

      // ===== 3. ER Diagram (Mermaid erDiagram & PlantUML Entity Crow's Foot) =====
      function renderERDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const entities = new Map();
        const edges = [];
        let curEntity = null;

        function ensureEnt(name, color) {
          const id = name.trim().replace(/^["']|["']$/g, "");
          if (!id) return null;
          if (!entities.has(id)) entities.set(id, { id, fields: [], color: normalizeDiagramColor(color) });
          else if (color) entities.get(id).color = normalizeDiagramColor(color);
          return entities.get(id);
        }

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || line === "erDiagram" || /^@(start|end)uml\b/i.test(line) || line.startsWith("%%") || line.startsWith("'") || /^(?:skinparam|hide|title)/i.test(line)) continue;
          if (curEntity) {
            if (line === "}") { curEntity = null; continue; }
            if (/^[-=_]{2,}$/.test(line)) continue;
            curEntity.fields.push(line.replace(/^\*\s*/, "PK "));
            continue;
          }
          const entOpen = line.match(/^(?:entity\s+)?(?:"([^"]+)"\s+as\s+)?([A-Za-z0-9_.\u4e00-\u9fff-]+)(?:\s+(#[A-Za-z0-9]+))?\s*\{\s*$/i);
          if (entOpen) { curEntity = ensureEnt(entOpen[2], entOpen[3]); continue; }

          const rel = line.match(/^([A-Za-z0-9_.\u4e00-\u9fff-]+)\s+([|o}][|o{]?(?:--|\.\.)[|o{][|o}]?)\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)(?:\s*:\s*(.+))?$/);
          if (rel) {
            ensureEnt(rel[1]); ensureEnt(rel[3]);
            edges.push({ left: rel[1], right: rel[3], op: rel[2], label: (rel[4] || "").trim().replace(/^"|"$/g, "") });
          }
        }

        const list = Array.from(entities.values());
        if (!list.length) return `<pre><span class="lang-badge">er</span><code>${escapeHtml(rawCode)}</code></pre>`;

        for (const e of list) {
          const maxU = Math.max(10, measureTextUnits(e.id), ...e.fields.map(measureTextUnits));
          e.w = Math.max(176, Math.ceil(maxU * 7.5) + 30);
          e.h = 34 + Math.max(1, e.fields.length) * 20 + 14;
        }
        const cols = Math.min(3, Math.max(1, Math.ceil(Math.sqrt(list.length))));
        const hGap = 54, vGap = 62, padX = 30, padY = 26;
        const rows = [];
        for (let i = 0; i < list.length; i += cols) rows.push(list.slice(i, i + cols));
        const rowWs = rows.map(r => r.reduce((a, n) => a + n.w, 0) + Math.max(0, r.length - 1) * hGap);
        const totalW = Math.max(400, ...rowWs) + padX * 2;
        let curY = padY;
        rows.forEach((r, ri) => {
          let curX = (totalW - rowWs[ri]) / 2;
          const rh = Math.max(...r.map(n => n.h));
          for (const n of r) { n.x = curX; n.y = curY; curX += n.w + hGap; }
          curY += rh + vGap;
        });
        const totalH = Math.max(180, curY - vGap + padY);
        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`];

        for (const ed of edges) {
          const a = entities.get(ed.left), b = entities.get(ed.right);
          if (!a || !b) continue;
          const ax = a.x + a.w / 2, ay = a.y + a.h / 2, bx = b.x + b.w / 2, by = b.y + b.h / 2;
          const dash = ed.op.includes("..") ? ` stroke-dasharray="5 4"` : "";
          svg.push(`<path d="M ${ax} ${ay} L ${bx} ${by}" fill="none" stroke="var(--accent)" stroke-opacity="0.75" stroke-width="1.4"${dash}/>`);
          const mx = (ax + bx) / 2, my = (ay + by) / 2;
          const lbl = ed.label ? `${ed.op} ${ed.label}` : ed.op;
          const pw = Math.max(44, Math.ceil(measureTextUnits(lbl) * 6.8) + 14);
          svg.push(`<rect x="${mx - pw / 2}" y="${my - 9}" width="${pw}" height="18" rx="9" fill="var(--code-bg)" stroke="var(--border)" stroke-width="1"/>`);
          svg.push(`<text x="${mx}" y="${my + 3.5}" text-anchor="middle" fill="var(--accent)" font-family="SF Mono, Menlo, monospace" font-size="10.5">${escapeHtml(lbl)}</text>`);
        }

        list.forEach((e, ei) => {
          const hdrCol = e.color || DIAG_PALETTE[ei % DIAG_PALETTE.length];
          const hdrOp = e.color ? "1" : "0.20";
          const hdrText = e.color ? pickContrastTextColor(e.color) : "var(--heading)";
          svg.push(`<g transform="translate(${e.x}, ${e.y})">`);
          svg.push(`<rect x="0" y="0" width="${e.w}" height="${e.h}" rx="9" fill="var(--code-bg)" stroke="${hdrCol}" stroke-opacity="0.65" stroke-width="1.2"/>`);
          svg.push(`<path d="M 9 0 H ${e.w - 9} Q ${e.w} 0 ${e.w} 9 V 34 H 0 V 9 Q 0 0 9 0 Z" fill="${hdrCol}" fill-opacity="${hdrOp}"/>`);
          svg.push(`<line x1="0" y1="34" x2="${e.w}" y2="34" stroke="${hdrCol}" stroke-opacity="0.45" stroke-width="1"/>`);
          svg.push(`<text x="${e.w / 2}" y="22" text-anchor="middle" fill="${hdrText}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="13" font-weight="600">${escapeHtml(e.id)}</text>`);
          e.fields.forEach((f, fi) => {
            svg.push(`<text x="12" y="${52 + fi * 20}" fill="var(--text)" font-family="SF Mono, Menlo, monospace" font-size="11.5">${escapeHtml(f)}</text>`);
          });
          svg.push(`</g>`);
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "ER DIAGRAM", svg.join(""));
      }

      // ===== 4. Mindmap & WBS (Mermaid mindmap, PlantUML @startmindmap / @startwbs) =====
      function renderMindmapDiagram(rawCode, badgeLabel, isPlantUML) {
        const lines = stripPumlEnvelope(rawCode).split("\n");
        const stack = [];
        let root = null;

        for (const rawLine of lines) {
          if (!rawLine.trim() || /^\s*mindmap\b/i.test(rawLine) || rawLine.trim().startsWith("%%") || rawLine.trim().startsWith("'")) continue;
          let depth = 0, label = "";
          if (isPlantUML) {
            const m = rawLine.trim().match(/^([*+-]+)\s*(.+)$/);
            if (!m) continue;
            depth = m[1].length - 1;
            label = m[2].trim();
          } else {
            const m = rawLine.match(/^(\s*)(.+)$/);
            if (!m) continue;
            depth = Math.floor(m[1].replace(/\t/g, "  ").length / 2);
            label = m[2].trim()
              .replace(/^(?:root)?\(\((.+)\)\)$/, "$1")
              .replace(/^\((.+)\)$/, "$1")
              .replace(/^\[(.+)\]$/, "$1")
              .replace(/^\{\{(.+)\}\}$/, "$1");
          }
          const node = { label, depth, children: [] };
          if (!root) { root = node; stack.length = 0; stack.push(node); continue; }
          while (stack.length > 1 && stack[stack.length - 1].depth >= depth) stack.pop();
          stack[stack.length - 1].children.push(node);
          stack.push(node);
        }
        if (!root) return `<pre><span class="lang-badge">mindmap</span><code>${escapeHtml(rawCode)}</code></pre>`;

        const nodeH = 32, vGap = 14, hGap = 42;
        function measure(n) {
          n.w = Math.max(88, Math.ceil(measureTextUnits(n.label) * 7.6) + 28);
          n.h = nodeH;
          if (!n.children.length) { n.subH = n.h; return; }
          let sum = 0;
          for (const c of n.children) { measure(c); sum += c.subH; }
          n.subH = Math.max(n.h, sum + (n.children.length - 1) * vGap);
        }
        measure(root);

        let maxX = 0;
        function layout(n, x, topY, colorIdx) {
          n.x = x;
          n.y = topY + (n.subH - n.h) / 2;
          n.color = DIAG_PALETTE[colorIdx % DIAG_PALETTE.length];
          maxX = Math.max(maxX, n.x + n.w);
          let cy = topY;
          n.children.forEach((c, ci) => {
            layout(c, x + n.w + hGap, cy, n === root ? ci : colorIdx);
            cy += c.subH + vGap;
          });
        }
        const padX = 28, padY = 24;
        layout(root, padX, padY, 0);
        const totalW = Math.max(380, maxX + padX);
        const totalH = Math.max(140, root.subH + padY * 2);

        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`];
        function draw(n, isRoot) {
          for (const c of n.children) {
            const x1 = n.x + n.w, y1 = n.y + n.h / 2, x2 = c.x, y2 = c.y + c.h / 2;
            const mx = (x1 + x2) / 2;
            svg.push(`<path d="M ${x1} ${y1} C ${mx} ${y1}, ${mx} ${y2}, ${x2} ${y2}" fill="none" stroke="${c.color}" stroke-opacity="0.7" stroke-width="1.6"/>`);
          }
          const rx = isRoot ? 16 : 9;
          const stroke = isRoot ? "var(--accent)" : n.color;
          const fill = isRoot ? "var(--accent)" : "var(--surface)";
          const fillOp = isRoot ? "0.18" : "1";
          svg.push(`<rect x="${n.x}" y="${n.y}" width="${n.w}" height="${n.h}" rx="${rx}" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-width="${isRoot ? 1.6 : 1.2}"/>`);
          svg.push(`<text x="${n.x + n.w / 2}" y="${n.y + 20}" text-anchor="middle" fill="var(--heading)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5" font-weight="${isRoot ? 600 : 500}">${escapeHtml(n.label)}</text>`);
          for (const c of n.children) draw(c, false);
        }
        draw(root, true);
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "MINDMAP", svg.join(""));
      }

      // ===== 5. Pie Chart (Mermaid pie) =====
      function renderPieDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        let title = "";
        const items = [];
        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || line.startsWith("%%")) continue;
          const tMatch = line.match(/^(?:pie(?:\s+showData)?\s+)?title\s+(.+)$/i);
          if (tMatch) { title = tMatch[1].trim(); continue; }
          const itemMatch = line.match(/^"([^"]+)"\s*:\s*([0-9]+(?:\.[0-9]+)?)$/);
          if (itemMatch) items.push({ label: itemMatch[1], value: parseFloat(itemMatch[2]) });
        }
        const total = items.reduce((a, b) => a + b.value, 0);
        if (!items.length || total <= 0) return `<pre><span class="lang-badge">pie</span><code>${escapeHtml(rawCode)}</code></pre>`;

        const cx = 140, cy = title ? 150 : 126, r = 92;
        const legendX = 274;
        const maxLegU = Math.max(10, ...items.map(it => measureTextUnits(`${it.label} (${((it.value / total) * 100).toFixed(1)}%)`)));
        const totalW = Math.max(460, legendX + Math.ceil(maxLegU * 7.5) + 40);
        const totalH = Math.max(cy + r + 32, (title ? 66 : 36) + items.length * 26 + 24);
        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`];
        if (title) {
          svg.push(`<text x="${totalW / 2}" y="28" text-anchor="middle" fill="var(--heading)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="14" font-weight="600">${escapeHtml(title)}</text>`);
        }

        let angle = -Math.PI / 2;
        items.forEach((it, idx) => {
          const frac = it.value / total;
          const sweep = frac * Math.PI * 2;
          const color = DIAG_PALETTE[idx % DIAG_PALETTE.length];
          if (frac >= 0.999) {
            svg.push(`<circle cx="${cx}" cy="${cy}" r="${r}" fill="${color}"/>`);
          } else {
            const x1 = cx + r * Math.cos(angle), y1 = cy + r * Math.sin(angle);
            const x2 = cx + r * Math.cos(angle + sweep), y2 = cy + r * Math.sin(angle + sweep);
            const large = sweep > Math.PI ? 1 : 0;
            svg.push(`<path d="M ${cx} ${cy} L ${x1} ${y1} A ${r} ${r} 0 ${large} 1 ${x2} ${y2} Z" fill="${color}" stroke="var(--uml-bg)" stroke-width="1.5"/>`);
          }
          const ly = (title ? 66 : 42) + idx * 26;
          svg.push(`<rect x="${legendX}" y="${ly - 10}" width="12" height="12" rx="3" fill="${color}"/>`);
          svg.push(`<text x="${legendX + 20}" y="${ly}" fill="var(--text)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12">${escapeHtml(it.label)}  <tspan fill="var(--muted)">${it.value} (${(frac * 100).toFixed(1)}%)</tspan></text>`);
          angle += sweep;
        });
        svg.push(`<circle cx="${cx}" cy="${cy}" r="36" fill="var(--uml-bg)"/>`);
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "PIE CHART", svg.join(""));
      }

      // ===== 6. Gantt Chart (Mermaid gantt & PlantUML @startgantt) =====
      function renderGanttDiagram(rawCode, badgeLabel, isPlantUML) {
        const lines = stripPumlEnvelope(rawCode).split("\n");
        let title = "";
        let curSection = "";
        const tasks = [];
        let cursorDay = 0;
        const endById = new Map();

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || /^gantt$/i.test(line) || line.startsWith("%%") || line.startsWith("'") || /^(?:dateFormat|axisFormat|excludes|includes|Project\s+starts|saturday|sunday)/i.test(line)) continue;
          const tM = line.match(/^title\s+(.+)$/i);
          if (tM) { title = tM[1].trim(); continue; }
          const secM = line.match(/^(?:section\s+(.+)|--\s*(.+?)\s*--)$/i);
          if (secM) { curSection = (secM[1] || secM[2]).trim(); continue; }

          if (isPlantUML) {
            const pM = line.match(/^\[([^\]]+)\]\s+lasts\s+(\d+)\s*(day|days|week|weeks)/i);
            if (pM) {
              const dur = parseInt(pM[2], 10) * (/week/i.test(pM[3]) ? 7 : 1);
              tasks.push({ name: pM[1], section: curSection, start: cursorDay, dur, status: "" });
              endById.set(pM[1], cursorDay + dur);
              cursorDay += dur;
              continue;
            }
            const thenM = line.match(/^then\s+\[([^\]]+)\]\s+lasts\s+(\d+)\s*(day|days|week|weeks)/i);
            if (thenM) {
              const dur = parseInt(thenM[2], 10) * (/week/i.test(thenM[3]) ? 7 : 1);
              tasks.push({ name: thenM[1], section: curSection, start: cursorDay, dur, status: "" });
              endById.set(thenM[1], cursorDay + dur);
              cursorDay += dur;
            }
          } else {
            const m = line.match(/^([^:]+?)\s*:\s*(.+)$/);
            if (!m) continue;
            const name = m[1].trim();
            const parts = m[2].split(",").map(s => s.trim()).filter(Boolean);
            let status = "", id = "", start = cursorDay, dur = 3;
            for (const p of parts) {
              if (/^(?:done|active|crit|milestone)$/i.test(p)) status = p.toLowerCase();
              else if (/^after\s+(.+)$/i.test(p)) {
                const ref = p.replace(/^after\s+/i, "").trim();
                if (endById.has(ref)) start = endById.get(ref);
              } else if (/^(\d+)\s*([dhw])$/i.test(p)) {
                const dm = p.match(/^(\d+)\s*([dhw])$/i);
                const val = parseInt(dm[1], 10);
                dur = dm[2].toLowerCase() === "w" ? val * 7 : Math.max(1, val);
              } else if (!/^\d{4}-\d{2}-\d{2}$/.test(p) && !id) {
                id = p;
              }
            }
            tasks.push({ name, section: curSection, start, dur, status });
            if (id) endById.set(id, start + dur);
            cursorDay = Math.max(cursorDay, start + dur);
          }
        }
        if (!tasks.length) return `<pre><span class="lang-badge">gantt</span><code>${escapeHtml(rawCode)}</code></pre>`;

        const maxDay = Math.max(5, ...tasks.map(t => t.start + t.dur));
        const labelW = Math.min(220, Math.max(120, ...tasks.map(t => Math.ceil(measureTextUnits(t.name) * 7.5) + 24)));
        const chartW = 460;
        const totalW = labelW + chartW + 44;
        const topY = title ? 50 : 24;
        const rowH = 30;
        const totalH = topY + tasks.length * rowH + 34;

        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`];
        if (title) svg.push(`<text x="${totalW / 2}" y="26" text-anchor="middle" fill="var(--heading)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="14" font-weight="600">${escapeHtml(title)}</text>`);

        for (let g = 0; g <= 4; g++) {
          const gx = labelW + (chartW * g) / 4;
          svg.push(`<line x1="${gx}" y1="${topY}" x2="${gx}" y2="${totalH - 22}" stroke="var(--border)" stroke-width="1" stroke-dasharray="3 3"/>`);
          svg.push(`<text x="${gx}" y="${totalH - 7}" text-anchor="middle" fill="var(--muted)" font-family="SF Mono, Menlo, monospace" font-size="10">D${Math.round((maxDay * g) / 4)}</text>`);
        }

        const secColor = new Map();
        let sc = 0;
        tasks.forEach((t, idx) => {
          if (!secColor.has(t.section)) secColor.set(t.section, DIAG_PALETTE[(sc++) % DIAG_PALETTE.length]);
          const y = topY + idx * rowH;
          const bx = labelW + (t.start / maxDay) * chartW;
          const bw = Math.max(12, (t.dur / maxDay) * chartW);
          const col = t.status === "crit" ? "#E06C75" : (t.status === "done" ? "#98C379" : secColor.get(t.section));
          svg.push(`<text x="${labelW - 10}" y="${y + 18}" text-anchor="end" fill="var(--text)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11.5">${escapeHtml(t.name)}</text>`);
          svg.push(`<rect x="${bx}" y="${y + 5}" width="${bw}" height="18" rx="5" fill="${col}" fill-opacity="0.82"/>`);
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "GANTT CHART", svg.join(""));
      }

      // ===== 7. Timeline & User Journey =====
      function renderTimelineOrJourney(rawCode, badgeLabel, isJourney) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        let title = "";
        const groups = [];
        let cur = null;

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || /^(?:timeline|journey)$/i.test(line) || line.startsWith("%%")) continue;
          const tM = line.match(/^title\s+(.+)$/i);
          if (tM) { title = tM[1].trim(); continue; }
          const secM = line.match(/^section\s+(.+)$/i);
          if (secM) { cur = { title: secM[1].trim(), items: [] }; groups.push(cur); continue; }
          if (isJourney) {
            const jM = line.match(/^([^:]+?)\s*:\s*(\d+)(?:\s*:\s*(.*))?$/);
            if (jM) {
              if (!cur) { cur = { title: "Journey", items: [] }; groups.push(cur); }
              cur.items.push({ label: jM[1].trim(), score: parseInt(jM[2], 10), sub: (jM[3] || "").trim() });
            }
          } else {
            const parts = line.split(":").map(s => s.trim()).filter(Boolean);
            if (parts.length >= 2) {
              const period = { title: parts[0], items: parts.slice(1).map(s => ({ label: s })) };
              groups.push(period);
            } else if (parts.length === 1 && groups.length > 0) {
              groups[groups.length - 1].items.push({ label: parts[0] });
            }
          }
        }
        if (!groups.length) return `<pre><span class="lang-badge">${isJourney ? "journey" : "timeline"}</span><code>${escapeHtml(rawCode)}</code></pre>`;

        const colW = 168, gap = 22, padX = 26, topY = title ? 52 : 24;
        const maxItems = Math.max(1, ...groups.map(g => g.items.length));
        const totalW = Math.max(400, padX * 2 + groups.length * colW + Math.max(0, groups.length - 1) * gap);
        const totalH = topY + 46 + maxItems * 48 + 24;
        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`];
        if (title) svg.push(`<text x="${totalW / 2}" y="28" text-anchor="middle" fill="var(--heading)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="14" font-weight="600">${escapeHtml(title)}</text>`);
        svg.push(`<line x1="${padX}" y1="${topY + 18}" x2="${totalW - padX}" y2="${topY + 18}" stroke="var(--accent)" stroke-opacity="0.5" stroke-width="2"/>`);

        groups.forEach((g, gi) => {
          const x = padX + gi * (colW + gap);
          const col = DIAG_PALETTE[gi % DIAG_PALETTE.length];
          svg.push(`<rect x="${x}" y="${topY}" width="${colW}" height="34" rx="8" fill="${col}" fill-opacity="0.18" stroke="${col}" stroke-width="1.3"/>`);
          svg.push(`<text x="${x + colW / 2}" y="${topY + 21}" text-anchor="middle" fill="var(--heading)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5" font-weight="600">${escapeHtml(g.title)}</text>`);
          g.items.forEach((it, ii) => {
            const iy = topY + 48 + ii * 46;
            const scCol = isJourney ? (it.score >= 4 ? "#98C379" : (it.score >= 3 ? "#E5C07B" : "#E06C75")) : col;
            svg.push(`<rect x="${x}" y="${iy}" width="${colW}" height="36" rx="7" fill="var(--surface)" stroke="var(--border)" stroke-width="1"/>`);
            svg.push(`<rect x="${x}" y="${iy}" width="4" height="36" rx="2" fill="${scCol}"/>`);
            const text = isJourney ? `${it.label} (${it.score}/5)` : it.label;
            svg.push(`<text x="${x + 12}" y="${iy + 22}" fill="var(--text)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11.5">${escapeHtml(text.slice(0, 22))}</text>`);
          });
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || (isJourney ? "USER JOURNEY" : "TIMELINE"), svg.join(""));
      }

      // ===== 8. GitGraph (Mermaid gitGraph) =====
      function renderGitGraphDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const branches = ["main"];
        let curBranch = "main";
        const commits = [];
        const branchTip = new Map();

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || /^gitGraph\b/i.test(line) || line.startsWith("%%")) continue;
          let m;
          if ((m = line.match(/^branch\s+([A-Za-z0-9_.\-\/]+)/i))) {
            if (!branches.includes(m[1])) branches.push(m[1]);
            branchTip.set(m[1], branchTip.get(curBranch));
            curBranch = m[1];
          } else if ((m = line.match(/^(?:checkout|switch)\s+([A-Za-z0-9_.\-\/]+)/i))) {
            if (!branches.includes(m[1])) branches.push(m[1]);
            curBranch = m[1];
          } else if ((m = line.match(/^commit\b(.*)$/i))) {
            const idM = m[1].match(/id\s*:\s*"([^"]+)"/);
            const tagM = m[1].match(/tag\s*:\s*"([^"]+)"/);
            const idx = commits.length;
            const parent = branchTip.get(curBranch);
            commits.push({ idx, branch: curBranch, label: idM ? idM[1] : `c${idx + 1}`, tag: tagM ? tagM[1] : "", parents: parent != null ? [parent] : [] });
            branchTip.set(curBranch, idx);
          } else if ((m = line.match(/^merge\s+([A-Za-z0-9_.\-\/]+)/i))) {
            const idx = commits.length;
            const p1 = branchTip.get(curBranch), p2 = branchTip.get(m[1]);
            const parents = [p1, p2].filter(v => v != null);
            commits.push({ idx, branch: curBranch, label: `merge ${m[1]}`, tag: "", parents });
            branchTip.set(curBranch, idx);
          } else if ((m = line.match(/^cherry-pick\b(.*)$/i))) {
            const idx = commits.length;
            const parent = branchTip.get(curBranch);
            commits.push({ idx, branch: curBranch, label: "cherry-pick", tag: "", parents: parent != null ? [parent] : [] });
            branchTip.set(curBranch, idx);
          }
        }
        if (!commits.length) return `<pre><span class="lang-badge">gitGraph</span><code>${escapeHtml(rawCode)}</code></pre>`;

        const laneX = 110, stepX = 68, laneH = 48, padY = 30;
        const totalW = Math.max(420, laneX + commits.length * stepX + 48);
        const totalH = Math.max(120, padY * 2 + branches.length * laneH);
        const laneY = (b) => padY + branches.indexOf(b) * laneH + 16;

        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`];
        branches.forEach((b, bi) => {
          const y = padY + bi * laneH + 16;
          const col = DIAG_PALETTE[bi % DIAG_PALETTE.length];
          svg.push(`<line x1="${laneX - 10}" y1="${y}" x2="${totalW - 24}" y2="${y}" stroke="${col}" stroke-opacity="0.22" stroke-width="2"/>`);
          svg.push(`<rect x="14" y="${y - 11}" width="80" height="22" rx="6" fill="${col}" fill-opacity="0.18" stroke="${col}" stroke-width="1"/>`);
          svg.push(`<text x="54" y="${y + 4}" text-anchor="middle" fill="var(--heading)" font-family="SF Mono, Menlo, monospace" font-size="11">${escapeHtml(b.slice(0, 10))}</text>`);
        });

        commits.forEach(c => {
          const cx = laneX + c.idx * stepX + 24, cy = laneY(c.branch);
          const col = DIAG_PALETTE[branches.indexOf(c.branch) % DIAG_PALETTE.length];
          for (const pi of c.parents) {
            const p = commits[pi];
            const px = laneX + p.idx * stepX + 24, py = laneY(p.branch);
            const mx = (px + cx) / 2;
            svg.push(`<path d="M ${px} ${py} C ${mx} ${py}, ${mx} ${cy}, ${cx} ${cy}" fill="none" stroke="${col}" stroke-width="2"/>`);
          }
        });
        commits.forEach(c => {
          const cx = laneX + c.idx * stepX + 24, cy = laneY(c.branch);
          const col = DIAG_PALETTE[branches.indexOf(c.branch) % DIAG_PALETTE.length];
          svg.push(`<circle cx="${cx}" cy="${cy}" r="7.5" fill="var(--code-bg)" stroke="${col}" stroke-width="2.6"/>`);
          svg.push(`<text x="${cx}" y="${cy + 21}" text-anchor="middle" fill="var(--muted)" font-family="SF Mono, Menlo, monospace" font-size="10">${escapeHtml(c.label.slice(0, 12))}</text>`);
          if (c.tag) {
            svg.push(`<text x="${cx}" y="${cy - 12}" text-anchor="middle" fill="${col}" font-family="SF Mono, Menlo, monospace" font-size="10" font-weight="600">${escapeHtml(c.tag)}</text>`);
          }
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "GIT GRAPH", svg.join(""));
      }

      // ===== 9. Quadrant Chart & XY Chart =====
      function renderQuadrantDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        let title = "", xL = "", xR = "", yB = "", yT = "";
        const qLabels = ["", "", "", ""];
        const pts = [];
        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || /^quadrantChart$/i.test(line) || line.startsWith("%%")) continue;
          let m;
          if ((m = line.match(/^title\s+(.+)$/i))) title = m[1].trim();
          else if ((m = line.match(/^x-axis\s+(.+?)\s*-->\s*(.+)$/i))) { xL = m[1].trim(); xR = m[2].trim(); }
          else if ((m = line.match(/^y-axis\s+(.+?)\s*-->\s*(.+)$/i))) { yB = m[1].trim(); yT = m[2].trim(); }
          else if ((m = line.match(/^quadrant-([1-4])\s+(.+)$/i))) qLabels[parseInt(m[1], 10) - 1] = m[2].trim();
          else if ((m = line.match(/^([^:]+?)\s*:\s*\[\s*([0-9.]+)\s*,\s*([0-9.]+)\s*\]$/))) {
            pts.push({ label: m[1].trim(), x: parseFloat(m[2]), y: parseFloat(m[3]) });
          }
        }
        const W = 520, H = 380, padL = 64, padT = title ? 48 : 26, cw = 390, ch = 270;
        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">`];
        if (title) svg.push(`<text x="${W / 2}" y="26" text-anchor="middle" fill="var(--heading)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="14" font-weight="600">${escapeHtml(title)}</text>`);
        svg.push(`<rect x="${padL}" y="${padT}" width="${cw}" height="${ch}" rx="8" fill="var(--surface)" stroke="var(--border)" stroke-width="1.2"/>`);
        svg.push(`<line x1="${padL + cw / 2}" y1="${padT}" x2="${padL + cw / 2}" y2="${padT + ch}" stroke="var(--border)" stroke-width="1.2" stroke-dasharray="4 3"/>`);
        svg.push(`<line x1="${padL}" y1="${padT + ch / 2}" x2="${padL + cw}" y2="${padT + ch / 2}" stroke="var(--border)" stroke-width="1.2" stroke-dasharray="4 3"/>`);
        const qPos = [
          [padL + cw * 0.75, padT + 18], [padL + cw * 0.25, padT + 18],
          [padL + cw * 0.25, padT + ch - 10], [padL + cw * 0.75, padT + ch - 10]
        ];
        qLabels.forEach((ql, i) => {
          if (ql) svg.push(`<text x="${qPos[i][0]}" y="${qPos[i][1]}" text-anchor="middle" fill="var(--muted)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11">${escapeHtml(ql)}</text>`);
        });
        if (xL) svg.push(`<text x="${padL + 4}" y="${padT + ch + 20}" fill="var(--muted)" font-size="11">${escapeHtml(xL)}</text>`);
        if (xR) svg.push(`<text x="${padL + cw - 4}" y="${padT + ch + 20}" text-anchor="end" fill="var(--muted)" font-size="11">${escapeHtml(xR)}</text>`);
        if (yT) svg.push(`<text x="${padL - 8}" y="${padT + 12}" text-anchor="end" fill="var(--muted)" font-size="11">${escapeHtml(yT)}</text>`);
        if (yB) svg.push(`<text x="${padL - 8}" y="${padT + ch - 4}" text-anchor="end" fill="var(--muted)" font-size="11">${escapeHtml(yB)}</text>`);
        pts.forEach((p, idx) => {
          const px = padL + Math.max(0, Math.min(1, p.x)) * cw;
          const py = padT + (1 - Math.max(0, Math.min(1, p.y))) * ch;
          const col = DIAG_PALETTE[idx % DIAG_PALETTE.length];
          svg.push(`<circle cx="${px}" cy="${py}" r="6" fill="${col}"/>`);
          svg.push(`<text x="${px}" y="${py - 10}" text-anchor="middle" fill="var(--heading)" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="11">${escapeHtml(p.label)}</text>`);
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "QUADRANT CHART", svg.join(""));
      }

      function renderXYChartDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        let title = "", xCats = [], bars = [], lineVals = [];
        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || /^xychart/i.test(line) || line.startsWith("%%")) continue;
          let m;
          if ((m = line.match(/^title\s+"?([^"]+)"?$/i))) title = m[1].trim();
          else if ((m = line.match(/^x-axis\s+\[([^\]]+)\]/i))) xCats = m[1].split(",").map(s => s.trim().replace(/^"|"$/g, ""));
          else if ((m = line.match(/^bar\s+\[([^\]]+)\]/i))) bars = m[1].split(",").map(s => parseFloat(s.trim())).filter(n => !isNaN(n));
          else if ((m = line.match(/^line\s+\[([^\]]+)\]/i))) lineVals = m[1].split(",").map(s => parseFloat(s.trim())).filter(n => !isNaN(n));
        }
        const allVals = [...bars, ...lineVals];
        if (!allVals.length) return `<pre><span class="lang-badge">xychart</span><code>${escapeHtml(rawCode)}</code></pre>`;
        const maxV = Math.max(1, ...allVals) * 1.15;
        const n = Math.max(xCats.length, bars.length, lineVals.length);
        const W = Math.max(460, 80 + n * 58), H = 300, padL = 52, padT = title ? 46 : 24, cw = W - padL - 28, ch = H - padT - 42;
        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">`];
        if (title) svg.push(`<text x="${W / 2}" y="26" text-anchor="middle" fill="var(--heading)" font-size="14" font-weight="600">${escapeHtml(title)}</text>`);
        for (let g = 0; g <= 4; g++) {
          const gy = padT + (ch * g) / 4;
          const val = Math.round(maxV * (1 - g / 4));
          svg.push(`<line x1="${padL}" y1="${gy}" x2="${padL + cw}" y2="${gy}" stroke="var(--border)" stroke-width="1" stroke-dasharray="3 3"/>`);
          svg.push(`<text x="${padL - 8}" y="${gy + 4}" text-anchor="end" fill="var(--muted)" font-family="SF Mono, Menlo, monospace" font-size="10">${val}</text>`);
        }
        const slot = cw / n;
        for (let i = 0; i < n; i++) {
          const cx = padL + slot * (i + 0.5);
          if (bars[i] != null) {
            const bh = (bars[i] / maxV) * ch;
            const bw = Math.min(34, slot * 0.56);
            svg.push(`<rect x="${cx - bw / 2}" y="${padT + ch - bh}" width="${bw}" height="${bh}" rx="4" fill="#6FA6FF" fill-opacity="0.78"/>`);
          }
          svg.push(`<text x="${cx}" y="${padT + ch + 18}" text-anchor="middle" fill="var(--muted)" font-size="11">${escapeHtml(xCats[i] || String(i + 1))}</text>`);
        }
        if (lineVals.length) {
          const pts = lineVals.map((v, i) => `${padL + slot * (i + 0.5)},${padT + ch - (v / maxV) * ch}`);
          svg.push(`<polyline points="${pts.join(" ")}" fill="none" stroke="#98C379" stroke-width="2.2"/>`);
          lineVals.forEach((v, i) => {
            const cx = padL + slot * (i + 0.5), cy = padT + ch - (v / maxV) * ch;
            svg.push(`<circle cx="${cx}" cy="${cy}" r="4.5" fill="#98C379"/>`);
          });
        }
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "XY CHART", svg.join(""));
      }

      // ===== 10. Component / Deployment / UseCase / C4 / Block / Architecture / Requirement =====
      function renderBoxAndArrowDiagram(rawCode, badgeLabel, mode) {
        const lines = stripPumlEnvelope(rawCode).split("\n");
        const nodes = new Map();
        const edges = [];
        const containers = [];
        const cStack = [];
        const classDefs = new Map();
        const nodeStyles = new Map();

        function ensureNode(id, label, stereotype, shape, color) {
          const clean = id.trim().replace(/^["']|["']$/g, "");
          if (!clean) return null;
          if (!nodes.has(clean)) {
            nodes.set(clean, {
              id: clean, label: label || clean, stereotype: stereotype || "",
              shape: shape || "rect",
              color: normalizeDiagramColor(color),
              container: cStack.length > 0 ? cStack[cStack.length - 1] : null
            });
          } else {
            const n = nodes.get(clean);
            if (label && n.label === n.id) n.label = label;
            if (stereotype && !n.stereotype) n.stereotype = stereotype;
            if (color) n.color = normalizeDiagramColor(color);
          }
          return nodes.get(clean);
        }

        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || line.startsWith("%%") || line.startsWith("'") || /^(?:skinparam|title|!include|!define|LAYOUT_|SHOW_|HIDE_|left\s+to\s+right|top\s+to\s+bottom|C4\w+|architecture-beta|block-beta|requirementDiagram)/i.test(line)) continue;

          const cdM = line.match(/^classDef\s+([A-Za-z0-9_-]+)\s+(.+)$/i);
          if (cdM) { classDefs.set(cdM[1], parseMermaidStyleProps(cdM[2])); continue; }
          const stM = line.match(/^style\s+([A-Za-z0-9_.\u4e00-\u9fff-]+)\s+(.+)$/i);
          if (stM) { nodeStyles.set(stM[1], Object.assign({}, nodeStyles.get(stM[1]) || {}, parseMermaidStyleProps(stM[2]))); continue; }
          const clM = line.match(/^class\s+([A-Za-z0-9_.,\s\u4e00-\u9fff-]+?)\s+([A-Za-z0-9_-]+)$/i);
          if (clM) {
            const props = classDefs.get(clM[2]);
            if (props) for (const id of clM[1].split(",")) { const k = id.trim(); if (k) nodeStyles.set(k, Object.assign({}, nodeStyles.get(k) || {}, props)); }
            continue;
          }

          // C4 syntax: Person(id, "Label", "Desc"), System(...), Container(...), Component(...), Rel(a, b, "Label")
          const c4Bound = line.match(/^(?:System_Boundary|Container_Boundary|Enterprise_Boundary|Boundary)\s*\(\s*([^,]+)\s*,\s*"([^"]+)"[^)]*\)\s*\{?/i);
          if (c4Bound) {
            const g = { id: "c_" + containers.length, title: c4Bound[2], color: "" };
            containers.push(g); cStack.push(g.id); continue;
          }
          const c4Rel = line.match(/^(?:Rel|Rel_D|Rel_U|Rel_L|Rel_R|Rel_Back|BiRel)\s*\(\s*([^,]+)\s*,\s*([^,]+)\s*,\s*"([^"]*)"(?:\s*,\s*"([^"]*)")?/i);
          if (c4Rel) {
            ensureNode(c4Rel[1]); ensureNode(c4Rel[2]);
            const lbl = c4Rel[4] ? `${c4Rel[3]} [${c4Rel[4]}]` : c4Rel[3];
            edges.push({ from: c4Rel[1].trim(), to: c4Rel[2].trim(), label: lbl, dashed: false });
            continue;
          }
          const c4Node = line.match(/^(Person|Person_Ext|System|System_Ext|SystemDb|SystemQueue|Container|Container_Ext|ContainerDb|ContainerQueue|Component|Component_Ext|ComponentDb)\s*\(\s*([^,]+)\s*,\s*"([^"]+)"(?:\s*,\s*"([^"]*)")?/i);
          if (c4Node) {
            const kind = c4Node[1];
            const sh = /Db/i.test(kind) ? "db" : (/Person/i.test(kind) ? "actor" : "rect");
            ensureNode(c4Node[2], c4Node[3], kind, sh);
            continue;
          }

          // Container blocks: package/node/cloud/frame/folder/rectangle "Name" #Color {
          const contOpen = line.match(/^(package|node|cloud|frame|folder|rectangle|database|namespace|together|group)\s+(?:"([^"]+)"(?:\s+as\s+([A-Za-z0-9_.-]+))?|([A-Za-z0-9_.\u4e00-\u9fff-]+))(?:\s+(#[A-Za-z0-9]+))?\s*\{\s*$/i);
          if (contOpen) {
            const g = { id: "c_" + containers.length, title: contOpen[2] || contOpen[4] || contOpen[1], color: normalizeDiagramColor(contOpen[5]) };
            containers.push(g); cStack.push(g.id); continue;
          }
          if (line === "}") { if (cStack.length > 0) cStack.pop(); continue; }

          // Component / UseCase / Actor / Node declarations (with optional #color)
          const decl = line.match(/^(component|usecase|actor|interface|node|cloud|database|artifact|frame|folder|rectangle|storage|queue|stack|card|file|object|service)\s+(?:"([^"]+)"(?:\s+as\s+([A-Za-z0-9_.\u4e00-\u9fff-]+))?|\[([^\]]+)\](?:\s+as\s+([A-Za-z0-9_.\u4e00-\u9fff-]+))?|\(([^)]+)\)(?:\s+as\s+([A-Za-z0-9_.\u4e00-\u9fff-]+))?|:([^:]+):(?:\s+as\s+([A-Za-z0-9_.\u4e00-\u9fff-]+))?|([A-Za-z0-9_.\u4e00-\u9fff-]+))(?:\s*<<([^>]+)>>)?(?:\s+(#[A-Za-z0-9]+))?/i);
          if (decl) {
            const k = decl[1].toLowerCase();
            const label = decl[2] || decl[4] || decl[6] || decl[8] || decl[10];
            const id = decl[3] || decl[5] || decl[7] || decl[9] || label;
            const sh = k === "usecase" ? "ellipse" : (k === "actor" ? "actor" : (k === "database" ? "db" : "rect"));
            ensureNode(id, label, decl[11] || (k !== "rectangle" && k !== "component" ? k : ""), sh, decl[12]);
            continue;
          }

          // Connections: [A] --> [B] : label  |  :User: --> (Login)  |  A ..> B : uses
          const edgeM = line.match(/^(\[[^\]]+\]|\([^)]+\)|:[^:]+:|"[^"]+"|[A-Za-z0-9_.\u4e00-\u9fff-]+)\s*(<)?(-+|\.\.+|==+)(>)?\s*(\[[^\]]+\]|\([^)]+\)|:[^:]+:|"[^"]+"|[A-Za-z0-9_.\u4e00-\u9fff-]+)(?:\s*:\s*(.+))?$/);
          if (edgeM) {
            const parseTok = (tok) => {
              if (tok.startsWith("[") && tok.endsWith("]")) return ensureNode(tok.slice(1, -1), tok.slice(1, -1), "", "rect");
              if (tok.startsWith("(") && tok.endsWith(")")) return ensureNode(tok.slice(1, -1), tok.slice(1, -1), "", "ellipse");
              if (tok.startsWith(":") && tok.endsWith(":")) return ensureNode(tok.slice(1, -1), tok.slice(1, -1), "actor", "actor");
              return ensureNode(tok.replace(/^"|"$/g, ""));
            };
            const a = parseTok(edgeM[1]), b = parseTok(edgeM[5]);
            if (a && b) {
              const rev = Boolean(edgeM[2]) && !edgeM[4];
              edges.push({ from: rev ? b.id : a.id, to: rev ? a.id : b.id, label: (edgeM[6] || "").trim(), dashed: edgeM[3].startsWith(".") });
            }
          }
        }

        const list = Array.from(nodes.values());
        if (!list.length) return `<pre><span class="lang-badge">${escapeHtml(mode || "diagram")}</span><code>${escapeHtml(rawCode)}</code></pre>`;

        for (const n of list) {
          const maxU = Math.max(8, measureTextUnits(n.label), measureTextUnits(n.stereotype));
          n.w = Math.max(122, Math.ceil(maxU * 7.6) + 34);
          n.h = n.stereotype ? 50 : 40;
          if (n.shape === "ellipse") { n.w += 18; n.h = 44; }
        }

        const rank = new Map(list.map(n => [n.id, 0]));
        for (let it = 0; it < list.length; it++) {
          for (const e of edges) {
            if (e.from === e.to) continue;
            const nr = (rank.get(e.from) || 0) + 1;
            if (nr > (rank.get(e.to) || 0) && nr < list.length) rank.set(e.to, nr);
          }
        }
        const layers = new Map();
        const maxR = Math.max(...rank.values());
        if (maxR === 0 && list.length > 3) {
          list.forEach((n, i) => { const r = Math.floor(i / 3); if (!layers.has(r)) layers.set(r, []); layers.get(r).push(n); });
        } else {
          for (const n of list) { const r = rank.get(n.id) || 0; if (!layers.has(r)) layers.set(r, []); layers.get(r).push(n); }
        }
        const keys = Array.from(layers.keys()).sort((a, b) => a - b);
        const hGap = 42, vGap = 60, padX = 38, padY = 42;
        const rowWs = keys.map(k => layers.get(k).reduce((a, n) => a + n.w, 0) + Math.max(0, layers.get(k).length - 1) * hGap);
        const totalW = Math.max(400, ...rowWs) + padX * 2;
        let curY = padY;
        keys.forEach((k, i) => {
          const arr = layers.get(k);
          let curX = (totalW - rowWs[i]) / 2;
          const rh = Math.max(...arr.map(n => n.h));
          for (const n of arr) { n.x = curX; n.y = curY + (rh - n.h) / 2; curX += n.w + hGap; }
          curY += rh + vGap;
        });
        const totalH = Math.max(180, curY - vGap + padY);
        const uid = "b" + Math.random().toString(36).slice(2, 7);
        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${Math.ceil(totalW)} ${Math.ceil(totalH)}" width="${Math.ceil(totalW)}" height="${Math.ceil(totalH)}">`];
        svg.push(`<defs><marker id="${uid}-arr" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="8.5" markerHeight="8.5" orient="auto"><path d="M 1.5 1.5 L 8.5 5 L 1.5 8.5" fill="none" stroke="var(--accent)" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></marker></defs>`);

        const containerColorMap = new Map();
        containers.forEach((c, ci) => {
          const mem = list.filter(n => n.container === c.id);
          if (!mem.length) return;
          const cCol = c.color || DIAG_PALETTE[ci % DIAG_PALETTE.length];
          containerColorMap.set(c.id, cCol);
          const x1 = Math.min(...mem.map(n => n.x)) - 16, y1 = Math.min(...mem.map(n => n.y)) - 30;
          const x2 = Math.max(...mem.map(n => n.x + n.w)) + 16, y2 = Math.max(...mem.map(n => n.y + n.h)) + 14;
          svg.push(`<rect x="${x1}" y="${y1}" width="${x2 - x1}" height="${y2 - y1}" rx="12" fill="${cCol}" fill-opacity="0.065" stroke="${cCol}" stroke-opacity="0.55" stroke-width="1.2" stroke-dasharray="5 4"/>`);
          svg.push(`<text x="${x1 + 12}" y="${y1 + 19}" fill="${cCol}" font-size="11.5" font-weight="600">${escapeHtml(c.title)}</text>`);
        });

        for (const e of edges) {
          const a = nodes.get(e.from), b = nodes.get(e.to);
          if (!a || !b) continue;
          const ax = a.x + a.w / 2, ay = a.y + a.h / 2, bx = b.x + b.w / 2, by = b.y + b.h / 2;
          let d, lx, ly;
          if (Math.abs(ay - by) <= 22) {
            const x1 = ax < bx ? a.x + a.w : a.x, x2 = ax < bx ? b.x : b.x + b.w;
            d = `M ${x1} ${ay} L ${x2} ${by}`; lx = (x1 + x2) / 2; ly = ay - 12;
          } else {
            const y1 = ay < by ? a.y + a.h : a.y, y2 = ay < by ? b.y : b.y + b.h;
            const my = (y1 + y2) / 2;
            d = `M ${ax} ${y1} C ${ax} ${my}, ${bx} ${my}, ${bx} ${y2}`; lx = (ax + bx) / 2; ly = my;
          }
          const dash = e.dashed ? ` stroke-dasharray="5 4"` : "";
          svg.push(`<path d="${d}" fill="none" stroke="var(--accent)" stroke-opacity="0.82" stroke-width="1.4"${dash} marker-end="url(#${uid}-arr)"/>`);
          if (e.label) {
            const pw = Math.max(36, Math.ceil(measureTextUnits(e.label) * 7) + 14);
            svg.push(`<rect x="${lx - pw / 2}" y="${ly - 9}" width="${pw}" height="18" rx="9" fill="var(--code-bg)" stroke="var(--border)" stroke-width="1"/>`);
            svg.push(`<text x="${lx}" y="${ly + 3.5}" text-anchor="middle" fill="var(--text)" font-size="11">${escapeHtml(e.label)}</text>`);
          }
        }

        function semanticNodeAccent(n, idx) {
          const st = (n.stereotype || "").toLowerCase();
          if (st.includes("_ext")) return "#D19A66";
          if (n.shape === "actor" || st.includes("person")) return "#6FA6FF";
          if (n.shape === "db" || st.includes("db") || st.includes("database")) return "#56B6C2";
          if (st.includes("queue")) return "#C678DD";
          if (n.shape === "ellipse" || st.includes("usecase")) return "#98C379";
          if (n.container && containerColorMap.has(n.container)) return containerColorMap.get(n.container);
          return DIAG_PALETTE[idx % DIAG_PALETTE.length];
        }

        list.forEach((n, ni) => {
          const st = nodeStyles.get(n.id) || {};
          const customFill = st.fill || n.color;
          const accent = semanticNodeAccent(n, ni);
          const fill = customFill || accent;
          const fillOp = customFill ? "1" : "0.14";
          const stroke = st.stroke || customFill || accent;
          const titleFill = st.color || (customFill ? pickContrastTextColor(customFill) : "var(--heading)");
          const stereoFill = st.color || (customFill ? pickContrastTextColor(customFill) : accent);
          svg.push(`<g transform="translate(${n.x}, ${n.y})">`);
          if (n.shape === "ellipse") {
            svg.push(`<ellipse cx="${n.w / 2}" cy="${n.h / 2}" rx="${n.w / 2}" ry="${n.h / 2}" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="0.82" stroke-width="${st.strokeWidth || 1.3}"/>`);
          } else if (n.shape === "db") {
            svg.push(`<rect x="0" y="6" width="${n.w}" height="${n.h - 6}" rx="8" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="0.82" stroke-width="${st.strokeWidth || 1.25}"/>`);
            svg.push(`<ellipse cx="${n.w / 2}" cy="8" rx="${n.w / 2}" ry="6" fill="${fill}" fill-opacity="${customFill ? "0.9" : "0.28"}" stroke="${stroke}" stroke-opacity="0.85" stroke-width="1.25"/>`);
          } else {
            svg.push(`<rect x="0" y="0" width="${n.w}" height="${n.h}" rx="9" fill="${fill}" fill-opacity="${fillOp}" stroke="${stroke}" stroke-opacity="0.82" stroke-width="${st.strokeWidth || 1.25}"/>`);
          }
          if (n.stereotype) {
            svg.push(`<text x="${n.w / 2}" y="18" text-anchor="middle" fill="${stereoFill}" font-family="SF Mono, Menlo, monospace" font-size="10.5">«${escapeHtml(n.stereotype)}»</text>`);
            svg.push(`<text x="${n.w / 2}" y="36" text-anchor="middle" fill="${titleFill}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5" font-weight="600">${escapeHtml(n.label)}</text>`);
          } else {
            svg.push(`<text x="${n.w / 2}" y="${n.h / 2 + 4.5}" text-anchor="middle" fill="${titleFill}" font-family="-apple-system, BlinkMacSystemFont, PingFang SC, sans-serif" font-size="12.5" font-weight="600">${escapeHtml(n.label)}</text>`);
          }
          svg.push(`</g>`);
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "DIAGRAM", svg.join(""));
      }

      // ===== 11. Kanban / Sankey / Timing / Nwdiag / Salt / Packet / Radar / Treemap =====
      function renderKanbanDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const cols = [];
        let cur = null;
        for (const rawLine of lines) {
          if (!rawLine.trim() || /^\s*kanban\b/i.test(rawLine) || rawLine.trim().startsWith("%%")) continue;
          const indent = rawLine.match(/^(\s*)/)[1].length;
          const label = rawLine.trim().replace(/^[A-Za-z0-9_-]+\s*\[([^\]]+)\].*$/, "$1");
          if (indent <= 2) { cur = { title: label, cards: [] }; cols.push(cur); }
          else if (cur) { cur.cards.push(label); }
        }
        if (!cols.length) return `<pre><span class="lang-badge">kanban</span><code>${escapeHtml(rawCode)}</code></pre>`;
        const cw = 176, gap = 16, pad = 20;
        const maxC = Math.max(1, ...cols.map(c => c.cards.length));
        const W = pad * 2 + cols.length * cw + (cols.length - 1) * gap;
        const H = pad * 2 + 42 + maxC * 42;
        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">`];
        cols.forEach((c, ci) => {
          const x = pad + ci * (cw + gap);
          const col = DIAG_PALETTE[ci % DIAG_PALETTE.length];
          svg.push(`<rect x="${x}" y="${pad}" width="${cw}" height="${H - pad * 2}" rx="10" fill="var(--code-bg)" stroke="var(--border)" stroke-width="1"/>`);
          svg.push(`<text x="${x + 12}" y="${pad + 22}" fill="${col}" font-size="12.5" font-weight="600">${escapeHtml(c.title)}</text>`);
          c.cards.forEach((card, ki) => {
            const cy = pad + 36 + ki * 40;
            svg.push(`<rect x="${x + 8}" y="${cy}" width="${cw - 16}" height="32" rx="6" fill="var(--surface)" stroke="var(--border)" stroke-width="1"/>`);
            svg.push(`<text x="${x + 16}" y="${cy + 20}" fill="var(--text)" font-size="11.5">${escapeHtml(card.slice(0, 20))}</text>`);
          });
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "KANBAN", svg.join(""));
      }

      function renderSankeyDiagram(rawCode, badgeLabel) {
        const lines = rawCode.replace(/\r\n/g, "\n").split("\n");
        const flows = [];
        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || /^sankey/i.test(line) || line.startsWith("%%")) continue;
          const parts = line.split(",").map(s => s.trim());
          if (parts.length >= 3 && !isNaN(parseFloat(parts[2]))) {
            flows.push({ src: parts[0], dst: parts[1], val: parseFloat(parts[2]) });
          }
        }
        if (!flows.length) return `<pre><span class="lang-badge">sankey</span><code>${escapeHtml(rawCode)}</code></pre>`;
        const synth = "flowchart LR\n" + flows.map((f, i) => `N${i}S["${f.src}"] -->|${f.val}| N${i}D["${f.dst}"]`).join("\n");
        return renderMermaidFlowchart(synth, badgeLabel || "MERMAID SANKEY");
      }

      function renderTimingDiagram(rawCode, badgeLabel) {
        const lines = stripPumlEnvelope(rawCode).split("\n");
        const tracks = [];
        const trackMap = new Map();
        let curTime = 0;
        for (const rawLine of lines) {
          const line = rawLine.trim();
          if (!line || line.startsWith("'")) continue;
          let m;
          if ((m = line.match(/^(?:robust|concise|binary|clock)\s+"([^"]+)"\s+as\s+([A-Za-z0-9_]+)/i))) {
            const t = { id: m[2], label: m[1], points: [] }; tracks.push(t); trackMap.set(m[2], t);
          } else if ((m = line.match(/^@(\d+)$/))) {
            curTime = parseInt(m[1], 10);
          } else if ((m = line.match(/^([A-Za-z0-9_]+)\s+is\s+(.+)$/i))) {
            const t = trackMap.get(m[1]);
            if (t) t.points.push({ t: curTime, state: m[2].replace(/^"|"$/g, "") });
          }
        }
        if (!tracks.length) return `<pre><span class="lang-badge">timing</span><code>${escapeHtml(rawCode)}</code></pre>`;
        const maxT = Math.max(10, ...tracks.flatMap(tr => tr.points.map(p => p.t))) + 10;
        const labelW = 130, chartW = 460, rowH = 54, padY = 24;
        const W = labelW + chartW + 30, H = padY * 2 + tracks.length * rowH + 20;
        const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">`];
        tracks.forEach((tr, ti) => {
          const y = padY + ti * rowH;
          const col = DIAG_PALETTE[ti % DIAG_PALETTE.length];
          svg.push(`<text x="${labelW - 10}" y="${y + 24}" text-anchor="end" fill="var(--heading)" font-size="12" font-weight="600">${escapeHtml(tr.label)}</text>`);
          tr.points.forEach((pt, pi) => {
            const x1 = labelW + (pt.t / maxT) * chartW;
            const nextT = tr.points[pi + 1] ? tr.points[pi + 1].t : maxT;
            const x2 = labelW + (nextT / maxT) * chartW;
            svg.push(`<rect x="${x1}" y="${y + 6}" width="${Math.max(20, x2 - x1 - 2)}" height="28" rx="6" fill="${col}" fill-opacity="0.2" stroke="${col}" stroke-width="1.2"/>`);
            svg.push(`<text x="${(x1 + x2) / 2}" y="${y + 24}" text-anchor="middle" fill="var(--text)" font-size="11">${escapeHtml(pt.state)}</text>`);
          });
        });
        svg.push(`</svg>`);
        return wrapDiagramBox(badgeLabel || "PLANTUML TIMING", svg.join(""));
      }

      function renderPlantUMLSpecial(rawCode, type, badgeLabel) {
        const body = stripPumlEnvelope(rawCode);
        if (type === "puml_json") return renderJSONTree(body);
        if (type === "puml_yaml") return `<div class="code-file-view"><div class="code-file-header"><span>${escapeHtml(badgeLabel)}</span></div><div class="code-file-body">${renderCodeLines(body, "yaml")}</div></div>`;
        if (type === "puml_nwdiag") {
          const lines = body.split("\n");
          const nets = [];
          let cur = null;
          for (const rawLine of lines) {
            const l = rawLine.trim();
            const nm = l.match(/^network\s+([A-Za-z0-9_-]+)\s*\{?/i);
            if (nm) { cur = { name: nm[1], hosts: [] }; nets.push(cur); continue; }
            if (l === "}") { cur = null; continue; }
            const hm = l.match(/^([A-Za-z0-9_-]+)\s*(?:\[([^\]]+)\])?;?$/);
            if (cur && hm && !/^address\b/i.test(hm[1])) cur.hosts.push(hm[1]);
          }
          if (!nets.length) return `<pre><span class="lang-badge">nwdiag</span><code>${escapeHtml(rawCode)}</code></pre>`;
          const W = Math.max(460, ...nets.map(n => 130 + n.hosts.length * 124));
          const H = 30 + nets.length * 90;
          const svg = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">`];
          nets.forEach((n, ni) => {
            const y = 26 + ni * 88;
            const col = DIAG_PALETTE[ni % DIAG_PALETTE.length];
            svg.push(`<line x1="110" y1="${y}" x2="${W - 24}" y2="${y}" stroke="${col}" stroke-width="3"/>`);
            svg.push(`<text x="16" y="${y + 4}" fill="${col}" font-size="12" font-weight="600">${escapeHtml(n.name)}</text>`);
            n.hosts.forEach((h, hi) => {
              const hx = 130 + hi * 120;
              svg.push(`<line x1="${hx + 46}" y1="${y}" x2="${hx + 46}" y2="${y + 20}" stroke="${col}" stroke-width="1.4"/>`);
              svg.push(`<rect x="${hx}" y="${y + 20}" width="92" height="32" rx="7" fill="var(--surface)" stroke="var(--border)" stroke-width="1.2"/>`);
              svg.push(`<text x="${hx + 46}" y="${y + 40}" text-anchor="middle" fill="var(--heading)" font-size="11.5">${escapeHtml(h)}</text>`);
            });
          });
          svg.push(`</svg>`);
          return wrapDiagramBox(badgeLabel || "PLANTUML NWDIAG", svg.join(""));
        }
        // Salt wireframe / Packet / Radar / Treemap clean visual fallback card
        return `<div class="uml-box"><div class="uml-box-header"><span class="uml-badge">${escapeHtml(badgeLabel || "DIAGRAM")}</span></div><pre style="margin:0;text-align:left"><code>${escapeHtml(body)}</code></pre></div>`;
      }

      // ===== Master Diagram Dispatch =====
      function renderAnyDiagram(diagram, rawBlock) {
        switch (diagram.type) {
          case "flowchart": return renderMermaidFlowchart(rawBlock, diagram.badge);
          case "activity":  return renderPlantUMLActivityDiagram(rawBlock, diagram.badge);
          case "sequence":  return renderEnhancedSequenceDiagram(rawBlock, diagram.badge);
          case "uml":       return renderUMLClassDiagram(rawBlock, diagram.badge);
          case "state":     return renderStateDiagram(rawBlock, diagram.badge);
          case "er":        return renderERDiagram(rawBlock, diagram.badge);
          case "mindmap":   return renderMindmapDiagram(rawBlock, diagram.badge, false);
          case "puml_mindmap":
          case "puml_wbs":  return renderMindmapDiagram(rawBlock, diagram.badge, true);
          case "pie":       return renderPieDiagram(rawBlock, diagram.badge);
          case "gantt":     return renderGanttDiagram(rawBlock, diagram.badge, false);
          case "puml_gantt":return renderGanttDiagram(rawBlock, diagram.badge, true);
          case "timeline":  return renderTimelineOrJourney(rawBlock, diagram.badge, false);
          case "journey":   return renderTimelineOrJourney(rawBlock, diagram.badge, true);
          case "gitgraph":  return renderGitGraphDiagram(rawBlock, diagram.badge);
          case "quadrant":  return renderQuadrantDiagram(rawBlock, diagram.badge);
          case "xychart":   return renderXYChartDiagram(rawBlock, diagram.badge);
          case "kanban":    return renderKanbanDiagram(rawBlock, diagram.badge);
          case "sankey":    return renderSankeyDiagram(rawBlock, diagram.badge);
          case "timing":    return renderTimingDiagram(rawBlock, diagram.badge);
          case "c4":
          case "component":
          case "usecase":
          case "block":
          case "requirement":
            return renderBoxAndArrowDiagram(rawBlock, diagram.badge, diagram.type);
          case "puml_json":
          case "puml_yaml":
          case "puml_nwdiag":
          case "puml_salt":
          case "packet":
          case "radar":
          case "treemap":
            return renderPlantUMLSpecial(rawBlock, diagram.type, diagram.badge);
          default:
            return renderUMLClassDiagram(rawBlock, diagram.badge);
        }
      }
    """#
}
