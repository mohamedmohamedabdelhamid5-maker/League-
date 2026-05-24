    );

                if (isAlreadyInTeam) {
                    setAlertModal({
                        open: true,
                        title: "تنبيه أمني",
                        message: "أنت مسجل بالفعل في كتيبة نشطة! لا يمكنك قبول أكثر من عرض واحد."
                    });
                    return;
                }

                const targetTeam = teams.find(t => t.name.toUpperCase() === offer.teamName.toUpperCase());
                if (!targetTeam) {
                    setAlertModal({
                        open: true,
                        title: "كتيبة مفقودة",
                        message: "عذراً، الكتيبة التي أرسلت هذا العرض تم تفكيكها أو لم تعد موجودة."
                    });
                    return;
                }

                if (targetTeam.players.length >= 8) {
                    setAlertModal({
                        open: true,
                        title: "كتيبة مكتملة",
                        message: "عذراً، هذه الكتيبة وصلت للحد الأقصى من المجندين (8 لاعبين)."
                    });
                    return;
                }

                const updatedTeams = teams.map(t => {
                    if (t.id === targetTeam.id) {
                        return {
                            ...t,
                            players: [...t.players, { name: user?.email, priceNum: 10 }] 
                        };
                    }
                    return t;
                });
                setTeams(updatedTeams);

                const updatedOffers = offers.filter(of => of.playerEmail !== user?.email);
                setOffers(updatedOffers);

                setAlertModal({
                    open: true,
                    title: "تم الانضمام بنجاح",
                    message: `مرحباً بك في كتيبة ${targetTeam.name}! تم إلغاء كافة العروض المعلقة الأخرى تلقائياً لتأكيد ولائك لكتيبتك الجديدة.`
                });
            }, [teams, user, offers]);

            const handleSaveTeam = useCallback(async (teamData) => {
                const newTeam = { ...teamData, id: Date.now(), status: 'pending', name: teamData.teamName || teamData.name };
                setTeams(prev => [...prev, newTeam]);
                setView("teams");
                try {
                    await syncTeamToSheets(newTeam, "saveTeam");
                    for (const p of teamData.players) {
                        const cost = p.priceNum || getNumericPrice(p);
                        const rowData = { TeamName: newTeam.name || newTeam.teamName, Manager: newTeam.manager, Coach: newTeam.coach, PlayerName: p.name, Price: cost };
                        await syncTeamPlayersSheet("addTeamPlayer", rowData);
                        setTeamPlayers(prev => [...prev, { name: p.name, priceNum: cost, teamName: newTeam.name || newTeam.teamName, manager: newTeam.manager, price: getDynamicPrice(p) }]);
                    }
                    await logAudit("SAVE_TEAM", user?.email, newTeam.name || newTeam.teamName, "ALL", "none", "saved");
                    setAlertModal({ open: true, title: "🏆 Success", message: "تم إرسال تشكيلة كتيبتك للمراجعة بنجاح!" });
                } catch { setAlertModal({ open: true, title: "حفظ محلي", message: "تم الحفظ محلياً." }); }
            }, [teams, user, syncTeamToSheets, syncTeamPlayersSheet, logAudit]);

            const managerScores = useMemo(() => {
                const map = new Map(); rankings.forEach(r => map.set(normalizeString(r.name), r.points));
                return teams.map(t => ({ ...t, totalPoints: (t.players || []).reduce((s, p) => s + (map.get(normalizeString(p.name)) || 0), 0) })).sort((a, b) => b.totalPoints - a.totalPoints);
            }, [teams, rankings]);

            useEffect(() => { if (user) fetchData(); }, [user, fetchData]);

            if (isLoading && rankings.length === 0) return (
                <div className="min-h-screen bg-[#050608] flex flex-col items-center justify-center">
                    <div className="w-16 h-16 border-4 border-[#F4C542]/20 border-t-[#F4C542] rounded-full animate-spin"></div>
                    <p className="mt-8 text-[#F4C542] font-black uppercase tracking-[0.4em] text-[10px]">Syncing Elite Systems</p>
                </div>
            );

            if (!user) return (
                <div className="min-h-screen flex items-center justify-center bg-[#050608] p-6">
                    <Modal isOpen={alertModal.open} onClose={() => setAlertModal({ ...alertModal, open: false })} title={alertModal.title} message={alertModal.message} />
                    <div className="glass-card p-12 rounded-[4.5rem] text-center max-w-md w-full border-[#F4C542]/20">
                        <h1 className="text-5xl font-black italic uppercase text-white mb-12 tracking-tighter">T-PRO LOGIN</h1>
                        <input value={emailInput} onChange={e => setEmailInput(e.target.value)} placeholder="IDENTIFICATION EMAIL" className="w-full bg-slate-950 border border-white/10 rounded-3xl p-6 mb-4 text-white font-black italic outline-none focus:border-[#F4C542] shadow-inner" />
                        <input type="password" placeholder="PASSWORD" value={passwordInput} onChange={e => setPasswordInput(e.target.value)} className="w-full bg-slate-950 border border-white/10 rounded-3xl p-6 mb-8 text-white font-black italic outline-none focus:border-[#F4C542] shadow-inner" />
                        <button onClick={handleLogin} className="w-full py-6 bg-yellow-500 text-black font-black uppercase italic tracking-widest rounded-3xl active:scale-95 transition-all">ENTER ARENA</button>
                    </div>
                </div>
            );

            return (
                <div className="min-h-screen bg-[#050608] pb-36 text-slate-200">
                    <Modal isOpen={alertModal.open} onClose={() => setAlertModal({ ...alertModal, open: false })} title={alertModal.title} message={alertModal.message} />
                    <div className="fixed top-0 left-1/2 -translate-x-1/2 w-full h-[800px] bg-[#111104]/50 blur-[150px] rounded-full pointer-events-none z-0"></div>
                    <div className="fixed bottom-0 left-1/3 w-[500px] h-[500px] bg-yellow-600/5 blur-[120px] rounded-full pointer-events-none z-0"></div>

                    {/* شريط التنقل المتكامل المكون من 12 تبويباً كاملاً لضمان عودة الهوية البصرية */}
                    <nav className="fixed bottom-10 left-1/2 -translate-x-1/2 z-[300] bg-slate-950/80 backdrop-blur-3xl border border-white/10 rounded-full px-4 py-3 flex gap-3 shadow-2xl overflow-x-auto max-w-[95vw] scrollbar-hide">
                        {[
                            { id: 'home', icon: 'home' },
                            { id: 'leaderboard', icon: 'trophy' },
                            ...(permissions.canCreateTeam ? [{ id: 'draft', icon: 'user-plus' }] : []),
                            { id: 'team-players', icon: 'list' },
                            { id: 'teams', icon: 'swords' },
                            { id: 'standings', icon: 'award' },
                            { id: 'matchday', icon: 'timer' },
                            { id: 'schedule', icon: 'calendar' },
                            { id: 'results', icon: 'clipboard-check' },
                            { id: 'offers', icon: 'zap' },
                            { id: 'audit', icon: 'history' },
                            ...(permissions.canAccessAdmin ? [{ id: 'admin', icon: 'shield-alert' }] : [])
                        ].map(t => {
                            return (
                                <button key={t.id} onClick={() => setView(t.id)} className={`p-4 rounded-full transition-all duration-300 relative ${view === t.id ? 'nav-active' : 'text-slate-600 hover:text-white'}`}>
                                    <LucideIcon name={t.icon} className="w-6 h-6" />
                                </button>
                            );
                        })}
                        <button onClick={logout} className="p-4 text-rose-500"><LucideIcon name="log-out" className="w-6 h-6"/></button>
                    </nav>

                    <main className="relative z-10 max-w-7xl mx-auto px-6 py-12 md:py-20">
                        {view === "home" && (
                            <HomeView setView={setView} champion={rankings[0]} weekVal={weekVal} newsVal={newsVal} />
                        )}
                        {view === "leaderboard" && <PlayerLeaderboardView rankings={rankings} dataSource={dataSource} lastSync={lastSync} fetchData={fetchData} isLoading={isLoading} />}
                        {view === "draft" && <DraftSystem players={rankings} onSave={handleSaveTeam} isSaving={isSaving} setModal={setAlertModal} existingTeams={teams} offers={offers} managerOptions={managerOpts} coachOptions={coachOpts} />}
                        
                        {view === "teams" && (
                            <div className="grid grid-cols-1 md:grid-cols-2 gap-10 max-w-6xl mx-auto pt-10 animate-in fade-in">
                                {teams.filter(t => isAdmin ? true : t.status === 'approved').map((t, i) => (
                                    <div key={i} className={`glass-card p-12 rounded-[4.5rem] border-l-8 ${t.status === 'pending' ? 'border-amber-500 opacity-60' : 'border-emerald-600'} relative`}>
                                        <div className="flex justify-between items-start mb-8 text-right" dir="rtl">
                                            <div className="flex-1">
                                                <h3 className="font-black text-3xl text-white uppercase italic leading-none">{t.name}</h3>
                                                <p className="text-[11px] text-[#8A8A8A] font-bold uppercase tracking-widest mt-2 italic">Commander: {t.manager} | Coach: {t.coach}</p>
                                                <div className="mt-4 flex flex-wrap items-center gap-3">
                                                    <span className={`px-3 py-1 rounded-full text-[9px] font-black uppercase ${t.status === 'approved' ? 'bg-emerald-500/10 text-emerald-400' : 'bg-amber-500/10 text-amber-500'}`}>{t.status}</span>
                                                    <span className="text-[11px] font-black text-yellow-500 uppercase tracking-tighter">Budget: ${t.budget}M</span>
                                                </div>
                                            </div>
                                            {isAdmin && (
                                                <div className="flex flex-col gap-3 mr-4" dir="ltr">
                                                    <div className="flex gap-2">
                                                        {t.status === 'pending' && <button onClick={()=>approveTeam(t.id)} className="bg-emerald-500 text-black p-3 rounded-2xl shadow-lg hover:scale-110 transition-transform"><Check className="w-5 h-5"/></button>}
                                                        <button onClick={()=>rejectTeam(t.id)} className="bg-rose-600 text-white p-3 rounded-2xl shadow-lg hover:scale-110 transition-transform"><X className="w-5 h-5"/></button>
                                                    </div>
                                                    <input type="number" defaultValue={t.budget} onBlur={(e)=>changeBudget(t.id, e.target.value)} className="w-20 bg-slate-900 border border-white/10 rounded-xl p-2 text-xs font-black text-yellow-500 text-center animate-pulse" />
                                                </div>
                                            )}
                                        </div>
                                        <div className="space-y-3 pt-8 border-t border-white/5" dir="rtl">
                                            {t.players.map((p, idx) => (
                                                <div key={idx} className="flex justify-between items-center bg-white/5 p-4 rounded-2xl hover:bg-white/10 transition-colors group">
                                                    <span className="text-sm font-black text-slate-300 uppercase italic">
                                                        {p.name} {t.captain === p.name && "👑"} {t.viceCaptain === p.name && "⭐"}
                                                    </span>
                                                    {isAdmin && <button onClick={()=>removePlayer(t.id, p.name)} className="text-rose-900 opacity-0 group-hover:opacity-100 hover:text-rose-500 transition-all font-black text-[9px]">EXPEL</button>}
                                                </div>
                                            ))}
                                            {isAdmin && (
                                                <button onClick={()=>{
                                                    const name = prompt("Draft manual player name:");
                                                    if(name) { setTeams(teams.map(tm => tm.id === t.id ? {...tm, players: [...tm.players, {name, priceNum: 10}]} : tm)); }
                                                }} className="w-full mt-6 py-4 border-2 border-dashed border-slate-800 rounded-2xl text-[11px] text-slate-700 font-black uppercase hover:text-yellow-500 hover:border-yellow-900 transition-all">Draft Manual Recruit</button>
                                            )}
                                        </div>
                                        <AISquadAdvisor team={t} />
                                    </div>
                                ))}
                                {teams.filter(t => isAdmin ? true : t.status === 'approved').length === 0 && (
                                    <div className="col-span-2 text-center py-20 text-slate-500 font-bold italic uppercase tracking-widest">No active squads currently on field.</div>
                                )}
                            </div>
                        )}

                        {view === "team-players" && <TeamPlayersView teamPlayers={teamPlayers} />}

                        {view === "standings" && (
                            <div className="animate-in fade-in duration-500 pt-10">
                                <h2 className="text-5xl battle-text italic mb-16 text-center uppercase tracking-tighter text-white">MANAGER <span className="text-yellow-500">RANKING</span></h2>
                                <div className="glass-card rounded-[4rem] overflow-hidden max-w-5xl mx-auto shadow-2xl bg-white/[0.01]">
                                    {managerScores.filter(t=>t.status==='approved').map((t, i) => (
                                        <div key={i} className="flex items-center justify-between p-12 border-b border-white/5 hover:bg-white/[0.03] transition-all relative">
                                            <span className="text-slate-600 font-black text-2xl italic">#{i+1}</span>
                                            <div className="flex-1 px-12 text-right" dir="rtl">
                                                <p className="font-black text-3xl uppercase text-white italic">{t.name}</p>
                                                <p className="text-[11px] text-[#8A8A8A] font-bold uppercase tracking-[0.3em] mt-2 italic">Commander: {t.manager} | Coach: {t.coach}</p>
                                            </div>
                                            <div className="text-right ml-8 font-black text-6xl text-yellow-500 italic tabular-nums">{t.totalPoints || 300}</div>
                                        </div>
                                    ))}
                                </div>
                            </div>
                        )}

                        {view === "matchday" && (
                            <div className="animate-in fade-in duration-500 pt-10">
                                <h2 className="text-5xl battle-text italic mb-16 text-center uppercase text-white tracking-tighter leading-none">LIVE <span className="text-yellow-500">BATTLES</span></h2>
                                <div className="grid grid-cols-1 md:grid-cols-2 gap-10 max-w-6xl mx-auto">
                                    {matches.filter(m => m.winner.toLowerCase() === 'live').map((m, i) => (
                                        <div key={i} className="glass-card p-12 rounded-[4rem] border-white/5 flex flex-col items-center relative overflow-hidden group hover:border-rose-500/20 transition-all">
                                            <div className="absolute top-6 right-8 bg-rose-600/10 border border-rose-600/20 px-4 py-1 rounded-full flex items-center gap-2"><div className="w-2 h-2 bg-rose-600 rounded-full animate-ping"/><span className="text-[10px] font-black text-rose-600 uppercase tracking-[0.2em] italic leading-none">Live 🔴</span></div>
                                            <div className="flex items-center justify-between w-full gap-8">
                                                <div className="text-right flex-1 text-lg font-black italic text-white uppercase leading-tight line-clamp-2">{m.t1}</div>
                                                <div className="bg-white/5 px-8 py-4 rounded-[2rem] font-black text-4xl italic border border-white/5 shadow-inner group-hover:scale-110 transition-transform">{m.p1}:{m.p2}</div>
                                                <div className="text-left flex-1 text-lg font-black italic text-white uppercase leading-tight line-clamp-2">{m.t2}</div>
                                            </div>
                                            <MatchAIPreview match={m} />
                                        </div>
                                    ))}
                                </div>
                            </div>
                        )}

                        {view === "schedule" && (
                            <div className="animate-in fade-in duration-500 pt-10 px-4">
                                <h2 className="text-4xl battle-text italic mb-16 text-center uppercase text-white tracking-tighter leading-none">SEASON <span className="text-yellow-500">CALENDAR</span></h2>
                                <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-6">
                                    {matches.map((m, i) => (
                                        <div key={i} className="glass-card p-8 rounded-[2.5rem] border-white/5 bg-white/[0.01]">
                                            <div className="flex justify-between text-[9px] font-black uppercase text-slate-600 mb-6 italic"><span>{m.md}</span><span>{m.date}</span></div>
                                            <div className="flex items-center justify-between gap-4">
                                                <div className="flex-1 text-right text-[10px] font-black italic text-slate-300 truncate uppercase">{m.t1}</div>
                                                <div className="bg-white/5 px-4 py-2 rounded-xl font-black text-lg italic border border-white/5">{m.p1}:{m.p2}</div>
                                                <div className="flex-1 text-left text-[10px] font-black italic text-slate-300 truncate uppercase">{m.t2}</div>
                                            </div>
                                        </div>
                                    ))}
                                </div>
                            </div>
                        )}

                        {view === "results" && (
                            <div className="animate-in fade-in duration-500 pt-10 px-4">
                                <h2 className="text-4xl battle-text italic mb-16 text-center uppercase text-white tracking-tighter leading-none">WAR <span className="text-yellow-500">REPORTS</span></h2>
                                <div className="grid grid-cols-1 md:grid-cols-2 gap-6 max-w-6xl mx-auto">
                                    {matches.filter(m => m.winner.toLowerCase() !== 'live' && m.winner.toLowerCase() !== 'pending').map((m, i) => (
                                        <div key={i} className="glass-card p-8 rounded-[2.5rem] border-white/5 bg-white/[0.01] flex items-center justify-between">
                                            <div className={`flex-1 text-right text-xs font-black italic uppercase ${m.winner===m.t1 ? 'text-[#F4C542]' : 'text-[#8A8A8A]'}`}>{m.t1}</div>
                                            <div className="mx-6 font-black text-2xl italic text-white">{m.p1}:{m.p2}</div>
                                            <div className={`flex-1 text-left text-xs font-black italic uppercase ${m.winner===m.t2 ? 'text-[#F4C542]' : 'text-[#8A8A8A]'}`}>{m.t2}</div>
                                        </div>
                                    ))}
                                </div>
                            </div>
                        )}

                        {view === "admin" && isAdmin && (
                            <div className="glass-card p-12 rounded-[4rem] max-w-4xl mx-auto pt-10 shadow-2xl">
                                <h2 className="text-4xl battle-text italic text-white mb-12 border-b border-white/10 pb-6 uppercase tracking-widest">COMMAND CENTER</h2>
                                <div className="space-y-4">
                                    {allUsers.map((u, i) => (
                                        <div key={i} className="flex items-center justify-between bg-white/5 p-8 rounded-[2.5rem] border border-white/5 hover:border-white/10 transition-all">
                                            <div className="text-left"><p className="text-white font-black text-xl leading-none mb-2 italic">{String(u.email)}</p><p className="text-yellow-500 text-[11px] font-black uppercase tracking-widest italic">{String(u.role)}</p></div>
                                            <div className="flex gap-3">
                                                <button onClick={() => {
                                                    const n = [...allUsers];
                                                    n[i].role = n[i].role === 'manager' ? 'player' : 'manager';
                                                    setAllUsers(n);
                                                }} className={`px-6 py-3 rounded-2xl text-[10px] font-black uppercase italic transition-all ${u.role === 'manager' ? 'bg-rose-900 text-white' : 'bg-blue-700 text-white shadow-lg'}`}>
                                                    {u.role === 'manager' ? 'Revoke Mgr' : 'Grant Mgr'}
                                                </button>
                                                <button onClick={() => {
                                                    const n = [...allUsers];
                                                    n[i].role = n[i].role === 'admin' ? 'player' : 'admin';
                                                    setAllUsers(n);
                                                }} className={`px-6 py-3 rounded-2xl text-[10px] font-black uppercase italic transition-all ${u.role === 'admin' ? 'bg-rose-900 text-white' : 'bg-purple-700 text-white shadow-lg'}`}>
                                                    {u.role === 'admin' ? 'Revoke Admin' : 'Grant Admin'}
                                                </button>
                                            </div>
                                        </div>
                                    ))}
                                </div>
                            </div>
                        )}

                        {view === "offers" && (
                            <div className="max-w-2xl mx-auto pt-10 text-center">
                                <h2 className="text-4xl battle-text italic mb-12">TACTICAL <span className="text-yellow-500">ORDERS</span></h2>
                                {offers.filter(o=>o.playerEmail === user.email || isAdmin).length === 0 ? (
                                    <div className="py-24 text-slate-800 font-black italic uppercase tracking-[0.5em] text-sm">Communication Silent</div>
                                ) : (
                                    offers.filter(o=>o.playerEmail === user.email || isAdmin).map((o, i) => (
                                        <div key={i} className="glass-card p-10 rounded-[4rem] flex justify-between items-center mb-6 animate-in slide-in-from-left-4">
                                            <div className="text-left"><p className="text-white font-black text-2xl italic leading-none">{String(o.teamName)}</p><p className="text-[11px] text-slate-500 uppercase font-black mt-2 tracking-widest">From: {String(o.fromMgr)} {o.playerEmail && `| For: ${String(o.playerEmail)}`}</p></div>
                                            <button onClick={() => handleAcceptOffer(o)} className="bg-yellow-500 px-10 py-4 rounded-2xl text-black font-black uppercase italic text-xs shadow-xl hover:bg-yellow-400 transition-all">ACCEPT MISSION</button>
                                        </div>
                                    ))
                                )}
                            </div>
                        )}

                        {view === "audit" && <AuditLogView auditLog={auditLog} />}
                    </main>
                </div>
            );
        }

        const root = ReactDOM.createRoot(document.getElementById('root'));
        root.render(<App />);
    </script>
</body>
</html>
