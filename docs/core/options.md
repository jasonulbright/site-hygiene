# Options dialog

The Options dialog sets the connection, the scan scope, the refresh timer and the alerts.

## What it does

The dialog has five pages: **Connection**, **Scan**, **Live**, **Alerts** and **About**. **OK** saves every page. **Cancel** or Esc closes the dialog and keeps the old values.

## When to use it

Use it at the first start, when the site or the SQL Server changes, and to limit a scan to some areas.

## Requirements

None.

## Steps

### Open the dialog

Select **Options** in the sidebar. The dialog opens on the **Connection** page. The first start shows empty fields.

![The Connection page at the first start](../images/options-connection-empty.png)

### Connection

| Field | Meaning |
|---|---|
| **Site Code** | The three-character site code, for example `MCM`. It is read-only when the launcher chose a site. See [Sites](#sites). |
| **SMS Provider FQDN** | The server that has the SMS Provider role. The tool uses it for the provider connection of the console module. |
| **SQL Server (Optional)** | The instance that hosts `CM_<site>`: `FQDN` or `FQDN\Instance`. Blank skips Client Health and Inactive Devices. |
| **Trust the SQL Server Certificate** | Off by default: the tool validates the certificate. When on, the connection stays encrypted, but the certificate is not checked, and a person on the network can then read the queries and the sign-in. Select it only in a lab with a self-signed certificate. A saved value of on that no person selected in Options is set to off, and the log says so. |
| **Site Database Account** | The account of the site database connection: **Signed-in Windows Account** (default), **Another Windows Account** or **SQL Server Login**. See [Site database account](#site-database-account). |
| **User Name** | `DOMAIN\user` or `user@domain` for another Windows account, or the name of the SQL Server login. |
| **Password** | The password of that account. Leave it empty to keep the saved password. |

![The Connection page with values](../images/options-connection.png)

### Site Database Account

Only the SQL connection of **Client Health** and **Inactive Devices** uses this account. The scan and the other Live views use the signed-in account. The account needs `db_datareader` on `CM_<site>`.

**The computer account.** There is no separate choice for the computer account. Windows presents the computer account to a SQL Server on another computer only when the tool runs as the local system or the network service account. In that case, select **Signed-in Windows Account** and give `db_datareader` to `DOMAIN\COMPUTER$`. A tool that you start on your desktop never uses the computer account.

**Another Windows Account.**

- Windows does not check the password before the connection. A wrong password counts toward the account lockout of the domain.
- The tool asks SQL Server which account it authorizes. When SQL Server saw the signed-in account, the tool reads nothing and says so.
- The tool compiles a small piece of code with `Add-Type` for the Windows sign-in. Application control must allow that.

**SQL Server Login.** SQL Server must permit SQL Server authentication (mixed mode). The tool does not change SQL Server.

**The password.**

- Windows encrypts the password with DPAPI for the current Windows user. `SiteHygiene.prefs.json` holds only the encrypted value.
- The password is never in plain text in a file, in the log, in a script or on a command line.
- A stored password is for one site, one account, one user name and one SQL Server. After a change of one of them, enter the password again.
- Select **Signed-in Windows Account** and select **OK** to delete the password.

**Failed sign-in.** After a refused sign-in, the auto-refresh timer does not try the sign-in again. The other Live views still refresh. Select **Refresh All** to try again, or change the account or the password.

**Settings that the tool cannot read.** The tool never uses the signed-in account in place of another account. It reads nothing from the site database when a preferences file is damaged or locked, when it names an account kind that this version does not know, or when no password is stored for the account and the SQL Server. The same applies when a password is stored for the site and the preferences name no account. Correct the file, or select the **Site Database Account** again and select **OK**.

## Sites

The AppPackager Suite launcher chooses the site. Site Hygiene keeps its data for each site in `%LOCALAPPDATA%\AppPackagerData\sites\<SITE>\tools\site-hygiene`, for example `sites\AB1\tools\site-hygiene` and `sites\CD2\tools\site-hygiene`. The folder holds the last scan, the suppressions, the metrics history, the reports and the values of **Site Code**, **SMS Provider FQDN**, **SQL Server (Optional)**, **Site Database Account** and **User Name**. The theme and the window place are not site data and stay beside the script.

1. Choose the site in the launcher.
2. Start Site Hygiene. The **Site Code** field shows the site and is read-only. Its tooltip is `Change the site in the AppPackager Suite launcher, then restart this tool.`
3. When you change the site in the launcher while Site Hygiene is open, the window keeps its site. The footer shows `The launcher now uses site CD2. This window keeps site AB1 until you restart it.` Restart the tool to use the new site.

![The Connection page when the launcher chose the site](../images/options-connection-site.png)

The first start after an update copies the old data from the folder of the script into the site folder. The copy is checked and the old files stay where they are. A start with no site chosen uses the old files beside the script.

### Site in the footer

The footer of the main window shows the site on the right, for example `Site MCM`, a middle dot, and `cm01.contoso.com`. It shows `Site not set` while the site code or the provider is empty. The footer is read-only. Select the site text to open Options. You change the provider and the SQL Server here. You change the site code in the launcher.

### Scan

1. Select the **Scan** page.
2. Select the areas that a scan reads. The areas marked `(Slow)` read one object at a time from the SMS Provider. The areas marked `(Optional)` are off until you select them: **Distribution Point LEDBAT (Optional)** and **Distribution Point Content Validation (Optional)**. See [Optional checks](../reference/checks.md#optional-checks).
3. Optional: type a pause between provider calls in milliseconds, from 0 to 60000. The default is 0.
4. Optional: type the age in days from which check DPL-06 reports a deployment, from 30 to 5000. The default is 365.

![The Scan page](../images/options-scan.png)

A scan with every area that is not optional records the rescan delta. The findings of the optional checks are not part of the delta. A scan of some areas leaves the baseline unchanged.

### Live

1. Select the **Live** page.
2. Select the auto-refresh interval in minutes. `0` turns the timer off.
3. Select the inactivity threshold in days. The Inactive Devices view lists the devices with no DDR contact for more days than the threshold.

![The Live page](../images/options-live.png)

### Alerts

1. Select the **Alerts** page.
2. Select or clear **Enable Threshold Alerts**.
3. Select the deployment compliance floor in percent.

![The Alerts page](../images/options-alerts.png)

### About

The **About** page shows the version, a short description, the author and the license.

![The About page](../images/options-about.png)

### Theme

The **Dark Theme** switch at the bottom of the sidebar changes the theme of the window and of the dialog. The tool keeps the choice.

![The Findings view in the light theme](../images/light-findings.png)

![The Options dialog in the light theme](../images/light-options.png)

![The Relationships view in the light theme](../images/light-relationships.png)

![The Summary view in the light theme](../images/light-summary.png)

![The Deployments view in the light theme](../images/light-deployments.png)

![The Trends view in the light theme](../images/light-trends.png)

### Start again

The tool saves the open view, the theme and the window place. After a restart the window shows the same view.

![The window after a restart](../images/start-reopen.png)

## Options and settings of this page

See the tables above. [Settings](../reference/settings.md) lists the file keys.

## Limits

- Both the site code and the provider are required for a scan and a refresh.
- The scan areas message `Select at least one scan area that is not optional.` shows when you clear every area that is not optional. The pause message is `The pause must be a whole number of milliseconds from 0 to 60000.`
- A retired ConfigMgr Health Dashboard install is imported at the start. The import fills only settings that have no value yet.

## Troubleshooting

| Message or symptom | Cause | Fix |
|---|---|---|
| `Select at least one scan area that is not optional.` | Every area that is not optional is cleared. | Select an area. |
| `The pause must be a whole number of milliseconds from 0 to 60000.` | The pause is not a number in range. | Type a whole number from 0 to 60000. |
| `The age of an old deployment must be a whole number of days from 30 to 5000.` | The age is not a number in range. | Type a whole number from 30 to 5000. |

## Links

- [Settings](../reference/settings.md)
- [Getting started](../getting-started.md)
