-- Builds the text of Diagrams/index.html: every SVG figure in the folder with a caption
-- and a "Download PNG" button, for students who use Google Docs (it can't insert SVG).
-- Pure: export.lua reads the folder and writes the page.
--
-- The page is opened straight from disk, so it can't load anything: a file:// page may
-- not fetch its neighbors, and a canvas that has drawn a neighboring file can't be saved.
-- Each figure is therefore inside the page as a data: URL, which the <img> shows and the
-- button draws onto a canvas. An <img> also keeps one figure's ids and patterns from
-- clashing with another's, and never runs scripts in an SVG the student added.
local M = {}

M.FILE = 'index.html'
M.SCALE = 2 -- PNG pixels per SVG pixel

-- Page order, by the start of the file name: the order the course meets the diagrams.
-- Other SVG files in the folder go last.
M.KINDS = { 'Form chart', 'Frequency spectrum', 'Frequency over time', 'Holistic environment',
  'Stereo location', 'Loudness balance', 'Dynamic contour' }
M.OTHER = 'Other figures'

local B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'

function M.base64(s)
  local out = {}
  local function char(n) local i = (n & 63) + 1; return B64:sub(i, i) end
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = (a << 16) | ((b or 0) << 8) | (c or 0)
    out[#out + 1] = char(n >> 18) .. char(n >> 12)
      .. (b and char(n >> 6) or '=') .. (c and char(n) or '=')
  end
  return table.concat(out)
end

local function escape(s)
  return (tostring(s):gsub('[&<>"]', { ['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;', ['"'] = '&quot;' }))
end

local ENTITIES = { amp = '&', lt = '<', gt = '>', quot = '"', apos = "'" }

-- What the page needs from a figure's SVG text: its <title> (the diagram's heading) and
-- the root element's size. Either may be nil for an SVG this tool didn't write.
function M.info(svg)
  local root = svg:match('<svg[%s>][^>]*>') or svg:match('<svg>') or ''
  local title = svg:match('<title>(.-)</title>')
  if title then title = title:gsub('&(%a+);', ENTITIES) end
  if title and not title:match('%S') then title = nil end
  return {
    title = title,
    width = tonumber(root:match('%swidth="([%d%.]+)"') or root:match('%swidth="([%d%.]+)px"')),
    height = tonumber(root:match('%sheight="([%d%.]+)"') or root:match('%sheight="([%d%.]+)px"')),
  }
end

local function kind_of(name)
  for i, kind in ipairs(M.KINDS) do
    if name == kind or name:sub(1, #kind + 1) == kind .. ' ' then return i, kind end
  end
  return #M.KINDS + 1, M.OTHER
end

local function figure_html(f)
  local info = M.info(f.svg)
  local caption = escape(info.title or f.name)
  local size = info.width and info.height
    and (' width="%.14g" height="%.14g"'):format(info.width, info.height) or ''
  return table.concat({
    '<figure>',
    ('<img alt="%s"%s src="data:image/svg+xml;base64,%s">'):format(caption, size, M.base64(f.svg)),
    '<figcaption>',
    ('<span class="caption">%s</span>'):format(caption),
    ('<span class="file">%s.svg</span>'):format(escape(f.name)),
    ('<button type="button" data-name="%s">Download PNG</button>'):format(escape(f.name)),
    '<span class="status" role="status"></span>',
    '</figcaption>',
    '</figure>',
  }, '\n')
end

-- Only the page's own elements are styled: the figures are images, so nothing here can
-- change how they look.
local STYLE = [[
body { margin: 0 auto; max-width: 1140px; padding: 24px 20px 60px; background: #f4f4f2; color: #1f1f1f;
  font: 15px/1.45 -apple-system, "Segoe UI", Helvetica, Arial, sans-serif; }
h1 { font-size: 24px; margin: 0 0 8px; }
h2 { font-size: 18px; margin: 32px 0 12px; }
header p { margin: 4px 0; }
figure { margin: 0 0 20px; padding: 12px; background: #ffffff; border: 1px solid #d6d6d2; border-radius: 6px; }
img { display: block; max-width: 100%; height: auto; margin: 0 auto; }
figcaption { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 14px; margin-top: 10px;
  padding-top: 10px; border-top: 1px solid #e4e4e0; }
.caption { font-weight: 600; }
.file { color: #6a6a66; font-size: 13px; }
button { margin-left: auto; padding: 6px 14px; font: inherit; color: #ffffff; background: #2f5f9e;
  border: 0; border-radius: 4px; cursor: pointer; }
button:hover { background: #244a7c; }
.status { flex-basis: 100%; text-align: right; font-size: 13px; }
.status:empty { display: none; }
@media print { button, header p, .status { display: none; } figure { break-inside: avoid; } }]]

-- The canvas is drawn from a copy of the SVG whose own width and height are already
-- multiplied by SCALE, so every browser draws the shapes and letters at full size
-- instead of enlarging a small picture.
local SCRIPT = [[
'use strict';
const PREFIX = 'data:image/svg+xml;base64,';

function savePng(button) {
  const figure = button.closest('figure');
  const shown = figure.querySelector('img');
  const status = figure.querySelector('.status');
  const fail = () => {
    status.textContent = "This browser couldn't make the PNG. Try Chrome, Edge or Safari.";
  };
  status.textContent = '';
  const width = Number(shown.getAttribute('width')) || shown.naturalWidth;
  const height = Number(shown.getAttribute('height')) || shown.naturalHeight;
  if (!width || !height) return fail();

  const svg = atob(shown.getAttribute('src').slice(PREFIX.length)).replace(/<svg[^>]*>/, (tag) =>
    /\sviewBox=/.test(tag)
      ? tag.replace(/(\s(?:width|height)=")([\d.]+)/g, (all, start, n) => start + n * SCALE)
      : tag);

  const image = new Image();
  image.onerror = fail;
  image.onload = () => {
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(width * SCALE);
    canvas.height = Math.round(height * SCALE);
    const context = canvas.getContext('2d');
    context.fillStyle = '#ffffff';
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    try {
      canvas.toBlob((blob) => {
        if (!blob) return fail();
        const link = document.createElement('a');
        link.href = URL.createObjectURL(blob);
        link.download = button.dataset.name + '.png';
        document.body.appendChild(link);
        link.click();
        link.remove();
        setTimeout(() => URL.revokeObjectURL(link.href), 60000);
        status.textContent = 'Saved ' + link.download + '. Look in your Downloads folder.';
      }, 'image/png');
    } catch (error) {
      fail();
    }
  };
  image.src = PREFIX + btoa(svg);
}

document.addEventListener('click', (event) => {
  const button = event.target.closest('button[data-name]');
  if (button) savePng(button);
});]]

-- figures: list of {name = file name without .svg, svg = the file's text}.
-- opts.title: the song title, if the student set one. Returns the page's HTML.
function M.render(figures, opts)
  local title = opts and opts.title
  local heading = 'Mix diagrams' .. (title and title ~= '' and (': ' .. title) or '')
  local groups = {}
  for _, f in ipairs(figures) do
    local order, kind = kind_of(f.name)
    groups[order] = groups[order] or { kind = kind }
    table.insert(groups[order], f)
  end
  local out = {
    '<!DOCTYPE html>',
    '<html lang="en">',
    '<head>',
    '<meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
    '<title>' .. escape(heading) .. '</title>',
    '<style>',
    STYLE,
    '</style>',
    '</head>',
    '<body>',
    '<header>',
    '<h1>' .. escape(heading) .. '</h1>',
    '<p><strong>Google Docs:</strong> click Download PNG, then choose Insert &gt; Image &gt; '
      .. 'Upload from computer.</p>',
    '<p><strong>Word:</strong> insert the SVG file from your Diagrams folder, or the PNG.</p>',
    '<p>Each export rebuilds this page. Reload it to see the newest figures.</p>',
    '</header>',
    '<main>',
  }
  if #figures == 0 then out[#out + 1] = '<p>No figures yet. Export a diagram from the panel.</p>' end
  for order = 1, #M.KINDS + 1 do
    local group = groups[order]
    if group then
      table.sort(group, function(a, b) return a.name < b.name end)
      out[#out + 1] = '<section>'
      out[#out + 1] = '<h2>' .. escape(group.kind) .. '</h2>'
      for _, f in ipairs(group) do out[#out + 1] = figure_html(f) end
      out[#out + 1] = '</section>'
    end
  end
  out[#out + 1] = '</main>'
  out[#out + 1] = '<script>'
  out[#out + 1] = ('const SCALE = %d;'):format(M.SCALE)
  out[#out + 1] = SCRIPT
  out[#out + 1] = '</script>'
  out[#out + 1] = '</body>'
  out[#out + 1] = '</html>'
  return table.concat(out, '\n') .. '\n'
end

return M
