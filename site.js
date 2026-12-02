/* ── Scroll Reveal (progressive enhancement) ──────── */

const prefersReducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');

if (!prefersReducedMotion.matches) {
  document.documentElement.classList.add('has-reveal');
  const observer = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-visible');
          observer.unobserve(entry.target);
        }
      }
    },
    { threshold: 0.08, rootMargin: '0px 0px -30px 0px' }
  );
  requestAnimationFrame(() => {
    for (const el of document.querySelectorAll('.reveal')) {
      observer.observe(el);
    }
  });
} else {
  for (const el of document.querySelectorAll('.reveal')) {
    el.classList.add('is-visible');
  }
}

/* ── Chat Demo Animation ──────────────────────────── */

(function () {
  const chatBody = document.querySelector('.chat-animate');
  if (!chatBody || prefersReducedMotion.matches) {
    // No animation — show all immediately
    if (chatBody) {
      chatBody.querySelectorAll('.chat-msg').forEach(m => m.classList.add('is-shown'));
    }
    return;
  }

  const msgs = chatBody.querySelectorAll('.chat-msg');
  const typing = chatBody.querySelector('.chat-typing');
  let animated = false;

  const chatObserver = new IntersectionObserver((entries) => {
    if (entries[0].isIntersecting && !animated) {
      animated = true;
      chatObserver.disconnect();
      animateChat();
    }
  }, { threshold: 0.3 });

  chatObserver.observe(chatBody);

  function animateChat() {
    // Delays: user msg → typing → ai msg → user msg → typing → ai msg
    const delays = [];
    for (let i = 0; i < msgs.length; i++) {
      const isUser = msgs[i].querySelector('.chat-user');
      if (i === 0) { delays.push(150); }
      else if (isUser) { delays.push(delays[i-1] + 500); }
      else { delays.push(delays[i-1] + 750); } // AI responses take slightly longer
    }

    msgs.forEach((msg, i) => {
      const isAI = msg.querySelector('.chat-ai');
      if (isAI && typing) {
        // Show typing indicator before AI message
        setTimeout(() => {
          typing.classList.add('is-active');
          chatBody.scrollTop = chatBody.scrollHeight;
        }, delays[i] - 600);
      }
      setTimeout(() => {
        if (typing) typing.classList.remove('is-active');
        msg.classList.add('is-shown');
        chatBody.scrollTop = chatBody.scrollHeight;
      }, delays[i]);
    });
  }
})();

/* ── Interactive Mockup ───────────────────────────── */

(function () {
  const mockup = document.querySelector('.app-mockup');
  if (!mockup) return;

  // ── Dynamic date in Today view heading ──
  const todayHeading = mockup.querySelector('[data-view-id="today"] .mockup-heading');
  const greetingEl = mockup.querySelector('[data-view-id="today"] .mockup-greeting');
  if (todayHeading) {
    const lang = document.documentElement.lang || 'en';
    const now = new Date();
    try {
      todayHeading.textContent = now.toLocaleDateString(lang, { weekday: 'long', month: 'short', day: 'numeric' });
    } catch (e) {
      todayHeading.textContent = now.toLocaleDateString('en', { weekday: 'long', month: 'short', day: 'numeric' });
    }
    // Dynamic greeting based on time of day
    if (greetingEl) {
      const hour = now.getHours();
      const greetings = { en: ['Good morning','Good afternoon','Good evening'], 'zh-Hans': ['早上好','下午好','晚上好'], 'zh-Hant': ['早安','午安','晚安'], ja: ['おはようございます','こんにちは','こんばんは'], ko: ['좋은 아침입니다','안녕하세요','좋은 저녁입니다'], es: ['Buenos días','Buenas tardes','Buenas noches'], fr: ['Bonjour','Bon après-midi','Bonsoir'], de: ['Guten Morgen','Guten Tag','Guten Abend'], ru: ['Доброе утро','Добрый день','Добрый вечер'], ar: ['صباح الخير','مساء الخير','مساء الخير'] };
      const g = greetings[lang] || greetings.en;
      greetingEl.textContent = hour < 12 ? g[0] : hour < 18 ? g[1] : g[2];
    }
  }

  // ── Lock height to Today view ──
  const mainArea = mockup.querySelector('.mockup-main');
  const todayPanel = mockup.querySelector('[data-view-id="today"]');
  if (mainArea && todayPanel) {
    requestAnimationFrame(() => {
      const h = todayPanel.offsetHeight;
      if (h > 0) mainArea.style.height = h + 'px';
    });
  }

  // ── View switching ──
  const sidebarItems = mockup.querySelectorAll('.msb-item[data-view]');
  const views = mockup.querySelectorAll('.mockup-view[data-view-id]');

  for (const item of sidebarItems) {
    item.addEventListener('click', () => {
      const viewId = item.getAttribute('data-view');
      for (const si of sidebarItems) si.classList.remove('msb-active');
      item.classList.add('msb-active');
      for (const v of views) {
        v.classList.toggle('mockup-view-active', v.getAttribute('data-view-id') === viewId);
      }
    });
  }

  // ── Task completion + progress bar ──
  const todayView = mockup.querySelector('[data-view-id="today"]');
  if (!todayView) return;

  const progressFill = todayView.querySelector('.mockup-progress-fill');
  const progressText = todayView.querySelector('.mockup-progress-text');

  function updateProgress() {
    if (!progressFill || !progressText) return;
    const allCheckboxes = mockup.querySelectorAll('[data-view-id="today"] .mockup-checkbox');
    const total = allCheckboxes.length;
    const checked = mockup.querySelectorAll('[data-view-id="today"] .mockup-checkbox:checked').length;
    const pct = total > 0 ? Math.min(100, Math.round((checked / total) * 100)) : 0;
    progressFill.style.width = pct + '%';
    progressText.textContent = checked + '/' + total;
  }

  for (const cb of mockup.querySelectorAll('.mockup-checkbox')) {
    cb.addEventListener('change', updateProgress);
  }

  // Initialize (in case browser restores checkbox state)
  updateProgress();

  // ── Toast on task completion ──
  const toast = mockup.querySelector('.mockup-toast');
  const toastMsgs = { en: '✓ Task completed', 'zh-Hans': '✓ 任务已完成', 'zh-Hant': '✓ 任務已完成', ja: '✓ 完了', ko: '✓ 완료', es: '✓ Completada', fr: '✓ Terminée', de: '✓ Erledigt', ru: '✓ Выполнено', ar: '✓ تم الإنجاز' };
  let toastTimer = null;
  function showToast(checked) {
    if (!toast || !checked) return;
    const lang = document.documentElement.lang || 'en';
    toast.textContent = toastMsgs[lang] || toastMsgs.en;
    toast.classList.add('is-showing');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toast.classList.remove('is-showing'), 1500);
  }

  for (const cb of mockup.querySelectorAll('.mockup-checkbox')) {
    cb.addEventListener('change', () => showToast(cb.checked));
  }

  // ── Quick Capture button ──
  const captureBtn = mockup.querySelector('#mockup-capture-btn');
  if (captureBtn) {
    captureBtn.addEventListener('click', () => {
      // Toggle: button → input → button
      if (captureBtn.style.display === 'none') return;
      captureBtn.style.display = 'none';
      const input = document.createElement('input');
      input.type = 'text';
      input.className = 'msb-capture-input';
      input.placeholder = '+ New task…';
      captureBtn.parentNode.insertBefore(input, captureBtn);
      input.focus();

      function close() {
        input.remove();
        captureBtn.style.display = '';
      }

      input.addEventListener('blur', close);
      input.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' && input.value.trim()) {
          // Add task to Today view
          const todayTasks = mockup.querySelector('[data-view-id="today"] .mockup-tasks');
          if (todayTasks) {
            const label = document.createElement('label');
            label.className = 'mockup-task mockup-task-interactive';
            label.innerHTML = '<input type="checkbox" class="mockup-checkbox"/><span class="mockup-check"></span><span class="mockup-task-name">' + input.value.trim().replace(/</g,'&lt;') + '</span><span class="mockup-task-time" style="color:rgb(var(--accent));font-size:10px">new</span>';
            todayTasks.insertBefore(label, todayTasks.querySelector('.mockup-task-deferred'));
            // Wire up new checkbox
            const newCb = label.querySelector('.mockup-checkbox');
            newCb.addEventListener('change', () => { updateProgress(); showToast(newCb.checked); });
          }
          close();
          // Show toast
          if (toast) {
            toast.textContent = '+ ' + input.value.trim();
            toast.classList.add('is-showing');
            clearTimeout(toastTimer);
            toastTimer = setTimeout(() => toast.classList.remove('is-showing'), 1500);
          }
        } else if (e.key === 'Escape') {
          close();
        }
      });
    });
  }

  // ── Dynamic calendar grid ──
  const calTitle = mockup.querySelector('#mcal-month-title');
  const calGrid = mockup.querySelector('#mcal-grid');
  if (calTitle && calGrid) {
    const lang = document.documentElement.lang || 'en';
    const now = new Date();
    const year = now.getFullYear();
    const month = now.getMonth();
    const today = now.getDate();

    // Month title
    try {
      calTitle.textContent = now.toLocaleDateString(lang, { month: 'long', year: 'numeric' });
    } catch (e) {
      calTitle.textContent = now.toLocaleDateString('en', { month: 'long', year: 'numeric' });
    }

    // Day-of-week headers (Mon first)
    const dayNames = [];
    try {
      for (let i = 0; i < 7; i++) {
        // Jan 5 2026 is a Monday
        const d = new Date(2026, 0, 5 + i);
        dayNames.push(d.toLocaleDateString(lang, { weekday: 'narrow' }));
      }
    } catch (e) {
      dayNames.push('M','T','W','T','F','S','S');
    }
    for (const dn of dayNames) {
      const el = document.createElement('div');
      el.className = 'mcal-head';
      el.textContent = dn;
      calGrid.appendChild(el);
    }

    // First day of month (0=Sun, convert to Mon=0)
    const firstDay = new Date(year, month, 1).getDay();
    const startOffset = (firstDay + 6) % 7; // Mon=0
    const daysInMonth = new Date(year, month + 1, 0).getDate();
    const daysInPrev = new Date(year, month, 0).getDate();

    // Fake event/task dots on specific days relative to today
    const eventDays = new Set([today + 1, today + 4, today + 8, today - 3].filter(d => d >= 1 && d <= daysInMonth));
    const taskDays = new Set([today + 2, today + 6, today - 1].filter(d => d >= 1 && d <= daysInMonth));

    // Previous month filler
    for (let i = startOffset - 1; i >= 0; i--) {
      const el = document.createElement('div');
      el.className = 'mcal-day mcal-other';
      el.textContent = daysInPrev - i;
      calGrid.appendChild(el);
    }

    // Current month days
    for (let d = 1; d <= daysInMonth; d++) {
      const el = document.createElement('div');
      let cls = 'mcal-day';
      if (d === today) cls += ' mcal-today';
      else if (eventDays.has(d)) cls += ' mcal-has-event';
      else if (taskDays.has(d)) cls += ' mcal-has-task';
      el.className = cls;
      el.textContent = d;
      calGrid.appendChild(el);
    }

    // Next month filler (fill to complete the row)
    const totalCells = startOffset + daysInMonth;
    const remaining = (7 - (totalCells % 7)) % 7;
    for (let d = 1; d <= remaining; d++) {
      const el = document.createElement('div');
      el.className = 'mcal-day mcal-other';
      el.textContent = d;
      calGrid.appendChild(el);
    }

    // Fake event data pool (relative to today)
    const eventPool = [
      { title: calTitle.textContent.includes('月') ? '团队站会' : 'Team standup', time: '10:00', color: 'rgb(var(--accent))' },
      { title: calTitle.textContent.includes('月') ? '设计评审' : 'Design review', time: '14:30', color: 'rgb(168 116 32)' },
      { title: calTitle.textContent.includes('月') ? '1:1 会议' : '1:1 Meeting', time: '11:00', color: 'rgb(var(--accent))' },
      { title: calTitle.textContent.includes('月') ? '项目演示' : 'Project demo', time: '15:00', color: 'rgb(94 190 111)' },
      { title: calTitle.textContent.includes('月') ? '周计划' : 'Weekly planning', time: '09:30', color: 'rgb(var(--accent))' },
      { title: calTitle.textContent.includes('月') ? '截止：报告' : 'Due: Report', time: '17:00', color: 'rgb(var(--danger))' },
    ];
    const eventsLabel = mockup.querySelector('#mcal-events-label');
    const eventsList = mockup.querySelector('#mcal-events-list');
    const todayEventsHTML = eventsList ? eventsList.innerHTML : '';

    function renderDayEvents(dayNum) {
      if (!eventsList || !eventsLabel) return;
      const isToday = dayNum === today;
      // Show date in label
      if (isToday) {
        eventsLabel.textContent = eventsLabel.getAttribute('data-today-label') || eventsLabel.textContent;
      } else {
        if (!eventsLabel.getAttribute('data-today-label')) eventsLabel.setAttribute('data-today-label', eventsLabel.textContent);
        const d = new Date(year, month, dayNum);
        try {
          eventsLabel.textContent = d.toLocaleDateString(lang, { month: 'short', day: 'numeric' });
        } catch (e) { eventsLabel.textContent = dayNum + ''; }
      }

      if (isToday) {
        eventsList.innerHTML = todayEventsHTML;
        return;
      }

      // Generate events based on whether this day has dots
      const hasEvent = eventDays.has(dayNum);
      const hasTask = taskDays.has(dayNum);

      if (!hasEvent && !hasTask) {
        eventsList.innerHTML = '<div class="mockup-task" style="opacity:0.5;justify-content:center;font-size:11px;color:rgb(var(--text-muted))">' + (lang === 'zh-Hans' ? '无日程' : lang === 'zh-Hant' ? '無行程' : lang === 'ja' ? '予定なし' : lang === 'ko' ? '일정 없음' : 'No events') + '</div>';
        return;
      }

      // Pick 1-2 events deterministically based on day number
      const picked = [eventPool[dayNum % eventPool.length]];
      if (hasEvent && hasTask) picked.push(eventPool[(dayNum + 3) % eventPool.length]);

      eventsList.innerHTML = picked.map(ev =>
        '<div class="mockup-task"><span class="mockup-event-dot" style="background:' + ev.color + '"></span><span class="mockup-task-name">' + ev.title + '</span><span class="mockup-task-time">' + ev.time + '</span></div>'
      ).join('');
    }

    // Click to select a day and update events
    calGrid.addEventListener('click', (e) => {
      const day = e.target.closest('.mcal-day:not(.mcal-other)');
      if (!day) return;
      const prev = calGrid.querySelector('.mcal-selected');
      if (prev) prev.classList.remove('mcal-selected');
      if (!day.classList.contains('mcal-today')) day.classList.add('mcal-selected');
      renderDayEvents(parseInt(day.textContent, 10));
    });
  }

  // ── Changelog dynamic dates ──
  const logTimes = mockup.querySelectorAll('.mockup-log-time[data-log-offset]');
  if (logTimes.length > 0) {
    const now = new Date();
    const lang = document.documentElement.lang || 'en';
    // offsets: 0=today 10min ago, 1=today 35min ago, 2=today 2h ago, 3=yesterday, 4=2 days ago
    const offsets = [
      { ms: 10 * 60000, type: 'today' },
      { ms: 35 * 60000, type: 'today' },
      { ms: 2 * 3600000, type: 'today' },
      { ms: 24 * 3600000, type: 'yesterday' },
      { ms: 48 * 3600000, type: 'date' },
    ];
    for (const el of logTimes) {
      const idx = parseInt(el.getAttribute('data-log-offset'), 10);
      const o = offsets[idx] || offsets[0];
      const d = new Date(now.getTime() - o.ms);
      if (o.type === 'today') {
        const mins = Math.round(o.ms / 60000);
        if (mins < 60) el.textContent = mins + 'm';
        else el.textContent = Math.round(mins / 60) + 'h';
      } else if (o.type === 'yesterday') {
        // Use localized "yesterday" where possible
        try {
          const rtf = new Intl.RelativeTimeFormat(lang, { numeric: 'auto' });
          el.textContent = rtf.format(-1, 'day');
        } catch (e) { el.textContent = 'yesterday'; }
      } else {
        try {
          el.textContent = d.toLocaleDateString(lang, { month: 'short', day: 'numeric' });
        } catch (e) { el.textContent = (d.getMonth() + 1) + '/' + d.getDate(); }
      }
    }
  }
})();
