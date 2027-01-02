using Shared.Lang;
using Shared.Settings;
using Shared.Utils;

/// <summary>Proxy table and add/edit/delete/apply actions for the Settings → Proxies tab.</summary>
internal sealed class ProfilesEditor : UserControl
{
    private sealed class Item
    {
        public string Id = "";
        public ProxyProfile Profile = new();
        public override string ToString() => string.IsNullOrWhiteSpace(Profile.Name) ? Id : Profile.Name;
    }

    private readonly List<Item> items = new();
    private readonly DataGridView table = new()
    {
        AllowUserToAddRows = false,
        AllowUserToDeleteRows = false,
        AllowUserToOrderColumns = false,
        AllowUserToResizeRows = false,
        AutoGenerateColumns = false,
        AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill,
        BackgroundColor = SystemColors.Window,
        BorderStyle = BorderStyle.FixedSingle,
        ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.AutoSize,
        Dock = DockStyle.Fill,
        EditMode = DataGridViewEditMode.EditOnEnter,
        MultiSelect = false,
        ReadOnly = false,
        RowHeadersVisible = false,
        SelectionMode = DataGridViewSelectionMode.FullRowSelect,
    };
    private readonly DataGridViewCheckBoxColumn enabledColumn = new()
    {
        Name = "Enabled",
        FillWeight = 10,
        MinimumWidth = 64,
        TrueValue = true,
        FalseValue = false,
        ThreeState = false,
    };
    private readonly DataGridViewTextBoxColumn nameColumn = new() { Name = "Name", FillWeight = 20, MinimumWidth = 80, ReadOnly = true };
    private readonly DataGridViewTextBoxColumn pacColumn = new() { Name = "PacUrl", FillWeight = 36, MinimumWidth = 120, ReadOnly = true };
    private readonly DataGridViewTextBoxColumn manualColumn = new() { Name = "ManualProxy", FillWeight = 34, MinimumWidth = 100, ReadOnly = true };

    private readonly Button btnApply = new() { AutoSize = true };
    private readonly Button btnDisable = new() { AutoSize = true };
    private readonly Button btnTestPac = new() { AutoSize = true };
    private readonly Button btnAdd = new() { AutoSize = true };
    private readonly Button btnEdit = new() { AutoSize = true };
    private readonly Button btnDelete = new() { AutoSize = true };
    private readonly Button btnDuplicate = new() { AutoSize = true };
    private readonly Button btnMoveUp = new() { AutoSize = true };
    private readonly Button btnMoveDown = new() { AutoSize = true };
    private readonly Label lblActionStatus = new() { AutoSize = true, ForeColor = SystemColors.GrayText };

    public bool IsDirty { get; private set; }
    public event Action? ProfilesChanged;

    private int Dp(int logical) => LogicalToDeviceUnits(logical);

    public ProfilesEditor()
    {
        Dock = DockStyle.Fill;

        foreach (var kv in ProxyProfileManager.Profiles)
            items.Add(FromProfile(kv.Key, kv.Value));

        table.Columns.AddRange(enabledColumn, nameColumn, pacColumn, manualColumn);

        // No extra root padding — SettingsDialog.PrepareTab already applies the
        // shared tab inset so the table matches other tabs' panel width.
        var root = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 3,
            Padding = Padding.Empty,
            Margin = Padding.Empty,
        };
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        table.TabIndex = 0;
        root.Controls.Add(table, 0, 0);

        var actions = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = true,
            Margin = new Padding(0, Dp(8), 0, 0),
            TabIndex = 1,
        };
        // Match macOS: Apply | Test PAC | Add | Delete | Edit | Up | Down | Duplicate | Disable
        int actionTabIndex = 0;
        foreach (var button in new[] { btnApply, btnTestPac, btnAdd, btnDelete, btnEdit, btnMoveUp, btnMoveDown, btnDuplicate, btnDisable })
        {
            button.MinimumSize = new Size(Dp(72), 0);
            button.Margin = new Padding(0, 0, Dp(6), 0);
            button.TabIndex = actionTabIndex++;
            actions.Controls.Add(button);
        }
        root.Controls.Add(actions, 0, 1);

        lblActionStatus.Margin = new Padding(0, Dp(4), 0, 0);
        root.Controls.Add(lblActionStatus, 0, 2);

        Controls.Add(root);

        ApplyLanguage();
        RefreshTable(items.FirstOrDefault()?.Id);

        table.SelectionChanged += (_, _) => UpdateActionState();
        table.KeyDown += (_, e) =>
        {
            if (e.Control && e.KeyCode == Keys.N)
            {
                e.Handled = true;
                e.SuppressKeyPress = true;
                AddProfile();
            }
            else if (e.KeyCode == Keys.Delete)
            {
                e.Handled = true;
                e.SuppressKeyPress = true;
                DeleteProfile();
            }
            else if (e.KeyCode == Keys.Enter && table.CurrentCell?.ColumnIndex != enabledColumn.Index)
            {
                e.Handled = true;
                e.SuppressKeyPress = true;
                EditProfile();
            }
        };
        table.CellDoubleClick += (_, e) =>
        {
            // Ignore double-click on the Enabled checkbox column.
            if (e.RowIndex >= 0 && e.ColumnIndex != enabledColumn.Index)
                EditProfile();
        };
        table.CurrentCellDirtyStateChanged += (_, _) =>
        {
            if (table.IsCurrentCellDirty && table.CurrentCell is DataGridViewCheckBoxCell)
                table.CommitEdit(DataGridViewDataErrorContexts.Commit);
        };
        table.CellValueChanged += (_, e) =>
        {
            if (e.RowIndex < 0 || e.ColumnIndex != enabledColumn.Index)
                return;
            if (table.Rows[e.RowIndex].Tag is not Item item)
                return;
            bool on = table.Rows[e.RowIndex].Cells[enabledColumn.Index].Value is true;
            item.Profile.Enabled = on;
            // Overall column is the master switch for both modes.
            // Off → both modes off. On → enable any mode the profile actually has
            // (preserve existing mode flags when already on; otherwise turn on configured modes).
            if (!on)
            {
                item.Profile.PacEnabled = false;
                item.Profile.ManualEnabled = false;
            }
            else if (!item.Profile.PacEnabled && !item.Profile.ManualEnabled)
            {
                // Re-enabling from the table: turn on every mode that has a value.
                item.Profile.PacEnabled = item.Profile.HasPac;
                item.Profile.ManualEnabled = item.Profile.HasManual;
                // Empty profile: still mark overall enabled so the row is not stuck off.
                if (!item.Profile.PacEnabled && !item.Profile.ManualEnabled)
                {
                    item.Profile.PacEnabled = true;
                    item.Profile.ManualEnabled = true;
                }
            }
            IsDirty = true;
            ProfilesChanged?.Invoke();
        };
        btnApply.Click += (_, _) => ApplySelected();
        btnDisable.Click += (_, _) => DisableProxy();
        btnTestPac.Click += async (_, _) => await TestSelectedPacAsync();
        btnAdd.Click += (_, _) => AddProfile();
        btnEdit.Click += (_, _) => EditProfile();
        btnDelete.Click += (_, _) => DeleteProfile();
        btnDuplicate.Click += (_, _) => DuplicateProfile();
        btnMoveUp.Click += (_, _) => MoveSelected(-1);
        btnMoveDown.Click += (_, _) => MoveSelected(1);

        UiFont.ApplyTo(this);
    }

    public void ApplyLanguage()
    {
        btnApply.Text = Localization.Get("Button_Apply");
        btnDisable.Text = Localization.Get("Button_DisableProxy");
        btnTestPac.Text = Strings.Profile_TestPac;
        btnAdd.Text = Strings.Profile_Add;
        btnEdit.Text = Localization.Get("Profile_Edit");
        btnDuplicate.Text = Localization.Get("Proxy_Duplicate");
        btnMoveUp.Text = Localization.Get("Proxy_MoveUp");
        btnMoveDown.Text = Localization.Get("Proxy_MoveDown");
        btnDelete.Text = Strings.Profile_Delete;
        enabledColumn.HeaderText = Localization.Get("Column_Enabled");
        nameColumn.HeaderText = Strings.Profile_Field_Name;
        pacColumn.HeaderText = Localization.Get("Profile_Field_PacUrlFull");
        manualColumn.HeaderText = Localization.Get("Profile_Field_ManualProxy");
        UpdateActionState();
    }

    private Item? Selected =>
        table.SelectedRows.Count > 0 ? table.SelectedRows[0].Tag as Item : null;

    private static Item FromProfile(string id, ProxyProfile profile) =>
        new() { Id = id, Profile = Clone(profile) };

    internal static ProxyProfile Clone(ProxyProfile profile)
    {
        return new ProxyProfile
        {
            Name = profile.Name,
            Enabled = profile.Enabled,
            PacEnabled = profile.PacEnabled,
            ManualEnabled = profile.ManualEnabled,
            Kind = profile.Kind,
            PacUrl = profile.PacUrl,
            ManualProxy = profile.ManualProxy,
            WinHttpProxy = profile.WinHttpProxy,
            Dns = profile.Dns,
        };
    }

    private void RefreshTable(string? selectId)
    {
        table.Rows.Clear();
        int selectedIndex = -1;
        for (int i = 0; i < items.Count; i++)
        {
            var item = items[i];
            int rowIndex = table.Rows.Add(item.Profile.Enabled, item.Profile.Name, item.Profile.PacUrl, item.Profile.ManualProxy);
            table.Rows[rowIndex].Tag = item;
            if (selectId != null && item.Id.Equals(selectId, StringComparison.OrdinalIgnoreCase))
                selectedIndex = rowIndex;
        }
        if (selectedIndex < 0 && table.Rows.Count > 0)
            selectedIndex = 0;
        if (selectedIndex >= 0)
        {
            table.CurrentCell = table.Rows[selectedIndex].Cells[0];
            table.Rows[selectedIndex].Selected = true;
        }
        UpdateActionState();
    }

    private void UpdateActionState()
    {
        var item = Selected;
        bool hasSelection = item != null;
        bool isPac = item != null && !string.IsNullOrWhiteSpace(item.Profile.PacUrl);
        btnApply.Enabled = hasSelection;
        btnTestPac.Enabled = hasSelection && isPac;
        btnEdit.Enabled = hasSelection;
        btnDelete.Enabled = hasSelection;
        btnDuplicate.Enabled = hasSelection;
        int idx = hasSelection ? table.SelectedRows[0].Index : -1;
        btnMoveUp.Enabled = hasSelection && idx > 0;
        btnMoveDown.Enabled = hasSelection && idx >= 0 && idx < table.Rows.Count - 1;
        btnDisable.Enabled = true;
    }

    private string? ValidateId(string id, Item? editing)
    {
        var error = ProfileValidator.ValidateId(id);
        if (error != null)
            return error;
        if (items.Any(item => !ReferenceEquals(item, editing)
                              && item.Id.Equals(id, StringComparison.OrdinalIgnoreCase)))
            return string.Format(Localization.Get("Profile_Validation_DuplicateId"), id);
        return null;
    }

    private void AddProfile()
    {
        int n = 1;
        while (items.Any(item => item.Id.Equals($"profile_{n}", StringComparison.OrdinalIgnoreCase)))
            n++;
        string id = $"profile_{n}";
        var profile = new ProxyProfile
        {
            Name = $"Proxy {n}",
            Kind = ProxyProfile.KindManual,
            ManualProxy = "127.0.0.1:7890",
            PacUrl = "",
        };

        var dialog = new ProfileEditDialog(id, profile, isNew: true, id => ValidateId(id, null));
        ShowProfileEditor(dialog, () =>
        {
            var item = FromProfile(dialog.ProfileId, dialog.Profile);
            items.Add(item);
            IsDirty = true;
            RefreshTable(item.Id);
            ProfilesChanged?.Invoke();
        });
    }

    private void EditProfile()
    {
        if (Selected is not { } item)
            return;

        var dialog = new ProfileEditDialog(
            item.Id,
            item.Profile,
            isNew: false,
            id => ValidateId(id, item));
        ShowProfileEditor(dialog, () =>
        {
            item.Id = dialog.ProfileId;
            item.Profile = Clone(dialog.Profile);
            IsDirty = true;
            RefreshTable(item.Id);
            ProfilesChanged?.Invoke();
        });
    }

    private void ShowProfileEditor(ProfileEditDialog dialog, Action onSaved)
    {
        Form? owner = FindForm();
        if (owner != null)
            owner.Enabled = false;

        dialog.FormClosed += (_, _) =>
        {
            if (owner != null && !owner.IsDisposed)
                owner.Enabled = true;
            if (dialog.DialogResult == DialogResult.OK)
                onSaved();
        };

        try
        {
            if (owner != null)
                dialog.Show(owner);
            else
                dialog.Show();
        }
        catch
        {
            if (owner != null && !owner.IsDisposed)
                owner.Enabled = true;
            dialog.Dispose();
            throw;
        }
    }

    private void DuplicateProfile()
    {
        if (Selected is not { } item)
            return;
        var clone = Clone(item.Profile);
        string baseName = string.IsNullOrWhiteSpace(clone.Name) ? item.Id : clone.Name;
        clone.Name = $"{baseName} (copy)";
        int n = 2;
        while (items.Any(i => i.Profile.Name.Equals(clone.Name, StringComparison.OrdinalIgnoreCase)))
        {
            clone.Name = $"{baseName} (copy {n})";
            n++;
        }
        string newId = Guid.NewGuid().ToString("N");
        int index = items.IndexOf(item);
        var copy = FromProfile(newId, clone);
        items.Insert(index + 1, copy);
        IsDirty = true;
        RefreshTable(newId);
        ProfilesChanged?.Invoke();
    }

    private void MoveSelected(int offset)
    {
        if (Selected is not { } item)
            return;
        int from = items.IndexOf(item);
        int to = from + offset;
        if (to < 0 || to >= items.Count)
            return;
        items.RemoveAt(from);
        items.Insert(to, item);
        IsDirty = true;
        RefreshTable(item.Id);
        ProfilesChanged?.Invoke();
    }

    private void DeleteProfile()
    {
        if (Selected is not { } item)
            return;
        var answer = MessageBox.Show(
            FindForm(),
            string.Format(Strings.Profile_DeleteConfirm, item),
            Strings.Profile_DeleteTitle,
            MessageBoxButtons.YesNo,
            MessageBoxIcon.Question,
            MessageBoxDefaultButton.Button2);
        if (answer != DialogResult.Yes)
            return;

        int index = table.SelectedRows[0].Index;
        items.Remove(item);
        IsDirty = true;
        string? nextSelection = items.Count == 0 ? null : items[Math.Min(index, items.Count - 1)].Id;
        RefreshTable(nextSelection);
        ProfilesChanged?.Invoke();
    }

    private void ApplySelected()
    {
        if (Selected is not { } item)
            return;
        try
        {
            ProxyProfileManager.SetDefault(item.Id);
            var mode = item.Profile.ResolveMode(AppSettings.DefaultProfileMode);
            ProxyManager.ApplyProfile(item.Profile, mode);
            AppSettings.EnablePac = true;
            lblActionStatus.ForeColor = Color.DarkGreen;
            lblActionStatus.Text = string.Format(Localization.Get("Msg_ProxyApplied_Format"), item.Profile.Name);
            ProfilesChanged?.Invoke();
        }
        catch (Exception ex)
        {
            lblActionStatus.ForeColor = Color.Firebrick;
            lblActionStatus.Text = ex.Message;
            MessageBox.Show(FindForm(),
                string.Format(Localization.Get("Msg_ApplyProxyFailed_Format"), ex.Message),
                Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private void DisableProxy()
    {
        try
        {
            ProxyManager.Disable();
            AppSettings.EnablePac = false;
            lblActionStatus.ForeColor = SystemColors.GrayText;
            lblActionStatus.Text = Localization.Get("Msg_ProxyDisabled");
            ProfilesChanged?.Invoke();
        }
        catch (Exception ex)
        {
            MessageBox.Show(FindForm(),
                string.Format(Localization.Get("Msg_DisableProxyFailed_Format"), ex.Message),
                Strings.Title_Error, MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private async Task TestSelectedPacAsync()
    {
        if (Selected is not { } item || string.IsNullOrWhiteSpace(item.Profile.PacUrl))
            return;
        btnTestPac.Enabled = false;
        lblActionStatus.ForeColor = SystemColors.GrayText;
        lblActionStatus.Text = Strings.Profile_Test_Testing;
        try
        {
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(6) };
            using var resp = await http.GetAsync(item.Profile.PacUrl);
            resp.EnsureSuccessStatusCode();
            var content = await resp.Content.ReadAsStringAsync();
            bool looks = content.Contains("FindProxyForURL", StringComparison.Ordinal);
            lblActionStatus.ForeColor = looks ? Color.DarkGreen : Color.DarkOrange;
            lblActionStatus.Text = looks ? Strings.Profile_Test_Ok : Strings.Profile_Test_NotPac;
        }
        catch (Exception ex)
        {
            lblActionStatus.ForeColor = Color.Firebrick;
            lblActionStatus.Text = string.Format(Strings.Profile_Test_Failed,
                ex is TaskCanceledException ? Strings.Profile_Test_Timeout : ex.Message);
        }
        finally
        {
            UpdateActionState();
        }
    }

    private static string TryLoc(string key, string fallback)
    {
        try
        {
            var s = Localization.Get(key);
            if (!string.IsNullOrEmpty(s) && s != key) return s;
        }
        catch { /* ignore */ }
        return fallback;
    }

    public bool TryCommit(out Dictionary<string, ProxyProfile> profiles, out string error)
    {
        profiles = new Dictionary<string, ProxyProfile>();
        error = "";

        foreach (var item in items)
        {
            item.Profile.Normalize();
            var idError = ProfileValidator.ValidateId(item.Id);
            if (idError != null) { error = $"{item}: {idError}"; return false; }

            if (profiles.Keys.Any(key => key.Equals(item.Id, StringComparison.OrdinalIgnoreCase)))
            {
                error = string.Format(Localization.Get("Profile_Validation_DuplicateId"), item.Id);
                return false;
            }

            var invalid = ProfileValidator.Validate(item.Profile);
            if (invalid != null) { error = $"{item}: {invalid}"; return false; }

            profiles[item.Id] = Clone(item.Profile);
        }
        return true;
    }

    public IEnumerable<(string Id, string Name)> Snapshot() =>
        items.Select(item => (item.Id, item.ToString()));
}
