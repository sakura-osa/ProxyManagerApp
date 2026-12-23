using Shared.Lang;
using Shared.Settings;
using Shared.Utils;

/// <summary>Profile table and add/edit/delete actions for the Settings tab.</summary>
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
        EditMode = DataGridViewEditMode.EditProgrammatically,
        MultiSelect = false,
        ReadOnly = true,
        RowHeadersVisible = false,
        SelectionMode = DataGridViewSelectionMode.FullRowSelect,
    };
    private readonly DataGridViewTextBoxColumn nameColumn = new() { Name = "Name", FillWeight = 22, MinimumWidth = 80 };
    private readonly DataGridViewTextBoxColumn pacColumn = new() { Name = "PacUrl", FillWeight = 40, MinimumWidth = 120 };
    private readonly DataGridViewTextBoxColumn manualColumn = new() { Name = "ManualProxy", FillWeight = 38, MinimumWidth = 120 };
    private readonly Button btnAdd = new() { AutoSize = true };
    private readonly Button btnEdit = new() { AutoSize = true };
    private readonly Button btnDelete = new() { AutoSize = true };
    private readonly Button btnDuplicate = new() { AutoSize = true };
    private readonly Button btnMoveUp = new() { AutoSize = true };
    private readonly Button btnMoveDown = new() { AutoSize = true };

    public bool IsDirty { get; private set; }
    public event Action? ProfilesChanged;

    private int Dp(int logical) => LogicalToDeviceUnits(logical);

    public ProfilesEditor()
    {
        Dock = DockStyle.Fill;

        foreach (var kv in ProxyProfileManager.Profiles)
            items.Add(FromProfile(kv.Key, kv.Value));

        table.Columns.AddRange(nameColumn, pacColumn, manualColumn);

        var root = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 2,
            Padding = new Padding(Dp(4)),
        };
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.Controls.Add(table, 0, 0);

        var actions = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = false,
            Margin = new Padding(0, Dp(8), 0, 0),
        };
        foreach (var button in new[] { btnAdd, btnEdit, btnDuplicate, btnMoveUp, btnMoveDown, btnDelete })
        {
            button.MinimumSize = new Size(Dp(84), 0);
            button.Margin = new Padding(0, 0, Dp(8), 0);
            actions.Controls.Add(button);
        }
        root.Controls.Add(actions, 0, 1);
        Controls.Add(root);

        ApplyLanguage();
        RefreshTable(items.FirstOrDefault()?.Id);

        table.SelectionChanged += (_, _) => UpdateActionState();
        table.CellDoubleClick += (_, e) =>
        {
            if (e.RowIndex >= 0) EditProfile();
        };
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
        btnAdd.Text = Strings.Profile_Add;
        btnEdit.Text = Localization.Get("Profile_Edit");
        btnDuplicate.Text = Localization.Get("Proxy_Duplicate");
        btnMoveUp.Text = Localization.Get("Proxy_MoveUp");
        btnMoveDown.Text = Localization.Get("Proxy_MoveDown");
        btnDelete.Text = Strings.Profile_Delete;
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
        var clone = new ProxyProfile
        {
            Name = profile.Name,
            Kind = profile.Kind,
            PacUrl = profile.PacUrl ?? "",
            ManualProxy = profile.ManualProxy ?? "",
            Endpoint = profile.Endpoint ?? "",
            WinHttpProxy = profile.WinHttpProxy,
            Dns = profile.Dns,
            Icon = profile.Icon,
            Extra = profile.Extra == null ? null : new Dictionary<string, System.Text.Json.JsonElement>(profile.Extra),
        };
        clone.Normalize();
        return clone;
    }

    private void RefreshTable(string? selectedId = null)
    {
        table.Rows.Clear();
        int selectedIndex = -1;
        foreach (var item in items)
        {
            int rowIndex = table.Rows.Add(item.Profile.Name, item.Profile.PacUrl, item.Profile.ManualProxy);
            table.Rows[rowIndex].Tag = item;
            if (selectedId != null && item.Id.Equals(selectedId, StringComparison.OrdinalIgnoreCase))
                selectedIndex = rowIndex;
        }

        table.ClearSelection();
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
        bool hasSelection = Selected != null;
        btnEdit.Enabled = hasSelection;
        btnDuplicate.Enabled = hasSelection;
        btnDelete.Enabled = hasSelection;
        int index = Selected is { } item ? items.IndexOf(item) : -1;
        btnMoveUp.Enabled = index > 0;
        btnMoveDown.Enabled = index >= 0 && index < items.Count - 1;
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
            Name = Strings.Profile_NewName,
            PacUrl = "http://",
        };

        using var dialog = new ProfileEditDialog(id, profile, isNew: true, id => ValidateId(id, null));
        if (dialog.ShowDialog(FindForm()) != DialogResult.OK)
            return;

        var item = FromProfile(dialog.ProfileId, dialog.Profile);
        items.Add(item);
        IsDirty = true;
        RefreshTable(item.Id);
        ProfilesChanged?.Invoke();
    }

    private void EditProfile()
    {
        if (Selected is not { } item)
            return;

        using var dialog = new ProfileEditDialog(
            item.Id,
            item.Profile,
            isNew: false,
            id => ValidateId(id, item));
        if (dialog.ShowDialog(FindForm()) != DialogResult.OK)
            return;

        item.Id = dialog.ProfileId;
        item.Profile = Clone(dialog.Profile);
        IsDirty = true;
        RefreshTable(item.Id);
        ProfilesChanged?.Invoke();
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
            MessageBoxIcon.Question);
        if (answer != DialogResult.Yes)
            return;

        int index = table.SelectedRows[0].Index;
        items.Remove(item);
        IsDirty = true;
        string? nextSelection = items.Count == 0 ? null : items[Math.Min(index, items.Count - 1)].Id;
        RefreshTable(nextSelection);
        ProfilesChanged?.Invoke();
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
