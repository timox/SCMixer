// SPDX-License-Identifier: GPL-3.0-or-later
// Included after Controller. Only the VST UI thread touches these objects.
class StudioView final : public EditorView
{
    HWND bridge = nullptr, panel = nullptr;
    HANDLE job = nullptr;
    DWORD pid = 0;
    Controller &owner;
    studio::MeterLink link;
    static LRESULT CALLBACK receive(HWND hwnd, UINT message, WPARAM w, LPARAM l)
    {
        auto *view = reinterpret_cast<StudioView *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (!view)
            return DefWindowProcW(hwnd, message, w, l);
        if (message == studio::ready && !view->panel) {
            HWND child = reinterpret_cast<HWND>(l);
            DWORD childPid = 0;
            GetWindowThreadProcessId(child, &childPid);
            if (childPid != view->pid || GetParent(child) != hwnd)
                return 0;
            view->panel = child;
            view->owner.panels.push_back(child);
            view->owner.displays.emplace(child, &view->link);
            for (int i = 0; i < parameterCount; ++i)
                view->owner.send(child, i);
            if (view->owner.panels.size() == 1)
                view->owner.sendMessageID("studio.meters.on");
            return 0;
        }
        if (message == studio::edit && view->panel && w < WPARAM(parameterCount)) {
            const float plain = std::bit_cast<float>(uint32_t(l));
            if (!std::isfinite(plain))
                return 0;
            // Host callbacks may release their view synchronously.
            IPtr<StudioView> retain(view);
            IPtr<Controller> target(&view->owner);
            const auto id = tags[w];
            const auto v = std::clamp(target->plainParamToNormalized(id, plain), 0., 1.);
            if (target->beginEdit(id) == kResultOk) {
                const auto old = target->getParamNormalized(id);
                target->setParamNormalized(id, v);
                if (target->performEdit(id, v) != kResultOk)
                    target->setParamNormalized(id, old);
                target->endEdit(id);
            } else if (view->panel)
                target->send(view->panel, int(w));
            return 0;
        }
        if (message == WM_NCDESTROY) {
            view->bridge = nullptr; // The DAW can destroy its parent before removed().
            view->closePanel();
        }
        return DefWindowProcW(hwnd, message, w, l);
    }

    void closePanel()
    {
        bool stop = false;
        if (panel) {
            owner.displays.erase(panel);
            std::erase(owner.panels, panel);
            panel = nullptr;
            stop = owner.panels.empty();
        }
        link.close();
        if (job)
            CloseHandle(job); // KILL_ON_JOB_CLOSE also covers teardown before ready.
        job = nullptr;
        if (bridge) {
            SetWindowLongPtrW(bridge, GWLP_USERDATA, 0);
            DestroyWindow(bridge);
        }
        bridge = nullptr;
        if (stop)
            owner.sendMessageID("studio.meters.off");
    }

    bool launch(HWND parent)
    {
        wchar_t module[32768];
        DWORD n = GetModuleFileNameW(reinterpret_cast<HMODULE>(&__ImageBase), module, 32768);
        if (!n || n == 32768)
            return false;
        const auto dir = std::filesystem::path(module).parent_path() / L"Studio";
        const auto exe = dir / L"StudioWindow.exe";
        bridge = CreateWindowExW(0, L"STATIC", L"SCMixer Studio", WS_VISIBLE | WS_CHILD | WS_CLIPCHILDREN,
                                 0, 0, rect.getWidth(), rect.getHeight(), parent, nullptr, nullptr, nullptr);
        if (!bridge || !link.open(bridge, true))
            return false;
        SetWindowLongPtrW(bridge, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
        if (!SetWindowLongPtrW(bridge, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(receive)))
            return false;
        job = CreateJobObjectW(nullptr, nullptr);
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits, sizeof limits))
            return false;
        STARTUPINFOW start{};
        start.cb = sizeof start;
        PROCESS_INFORMATION process{};
        auto cmd = L"\"" + exe.wstring() + L"\" " + std::to_wstring(reinterpret_cast<uintptr_t>(bridge));
        if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, CREATE_SUSPENDED | CREATE_NO_WINDOW,
                            nullptr, dir.c_str(), &start, &process))
            return false;
        pid = process.dwProcessId;
        bool ok = AssignProcessToJobObject(job, process.hProcess) && ResumeThread(process.hThread) != DWORD(-1);
        if (!ok)
            TerminateProcess(process.hProcess, 1);
        CloseHandle(process.hThread);
        CloseHandle(process.hProcess);
        return ok;
    }

public:
    explicit StudioView(Controller *c) : EditorView(c), owner(*c) { setRect(ViewRect(0, 0, 900, 600)); }
    ~StudioView() override { closePanel(); }
    tresult PLUGIN_API isPlatformTypeSupported(FIDString type) override
    {
        return type && !strcmp(type, kPlatformTypeHWND) ? kResultTrue : kResultFalse;
    }
    tresult PLUGIN_API attached(void *parent, FIDString type) override
    {
        if (isAttached() || !IsWindow(HWND(parent)) || isPlatformTypeSupported(type) != kResultTrue)
            return kResultFalse;
        if (!launch(HWND(parent))) {
            closePanel();
            return kResultFalse;
        }
        return EditorView::attached(parent, type);
    }
    tresult PLUGIN_API removed() override
    {
        closePanel();
        return EditorView::removed();
    }
};

IPlugView *PLUGIN_API Controller::createView(FIDString name)
{
    return name && !strcmp(name, ViewType::kEditor) ? new StudioView(this) : nullptr;
}
